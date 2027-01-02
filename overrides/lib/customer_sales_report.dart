part of 'main.dart';

// Customer-specific invoice withdrawals report. Reads historical sale lines,
// never modifies invoices, inventory or payments.
// Only genuine, active customer accounts appear in the withdrawals picker.
// Some legacy imports placed a supplier-tagged entry in the customers collection.
// Do not classify by name alone: a business can legitimately be both.
bool vibIsCustomerAccountForWithdrawals(Map<String, dynamic> data) {
  if (data['active'] == false) return false;
  for (final key in ['accountType', 'partyType', 'type', 'role']) {
    final label = '${data[key] ?? ''}'.trim().toLowerCase();
    if (const ['supplier', 'suppliers', 'مورد', 'الموردين', 'موردين'].contains(label)) {
      return false;
    }
  }
  return '${data['name'] ?? ''}'.trim().isNotEmpty;
}

bool vibCustomerInvoiceMatches(String customerId, String customerName, Map<String, dynamic> invoice) {
  final recordedId = (invoice['customerId'] ?? '').toString().trim();
  if (recordedId.isNotEmpty) return recordedId == customerId;
  final recordedName = (invoice['customerName'] ?? '').toString().trim();
  return customerName.isNotEmpty && invoiceSearchText(recordedName) == invoiceSearchText(customerName);
}

List<Map<String, dynamic>> vibCustomerInvoiceLines(Map<String, dynamic> invoice) =>
    _saleReturnInvoiceItems(invoice);

class CustomerSalesReportPage extends StatefulWidget {
  const CustomerSalesReportPage({super.key});
  @override State<CustomerSalesReportPage> createState() => _CustomerSalesReportPageState();
}

class _CustomerSalesReportPageState extends State<CustomerSalesReportPage> {
  late DateTime from, to;
  late Stream<QuerySnapshot<Map<String, dynamic>>> salesStream, returnsStream;
  String? customerId;
  String customerName = '';
  bool exporting = false;

  @override void initState() {
    super.initState();
    final now = tz.TZDateTime.now(tz.getLocation('Africa/Cairo'));
    setDates(DateTime(now.year, now.month, 1), DateTime(now.year, now.month, now.day));
  }

  void setDates(DateTime first, DateTime last) {
    from = first;
    to = last;
    salesStream = db.collection('sales')
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(movementReportBoundary(from)))
        .where('createdAt', isLessThan: Timestamp.fromDate(movementReportBoundary(to, next: true)))
        .orderBy('createdAt', descending: true).snapshots(includeMetadataChanges: true);
    returnsStream = db.collection('salesReturns')
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(movementReportBoundary(from)))
        .where('createdAt', isLessThan: Timestamp.fromDate(movementReportBoundary(to, next: true)))
        .orderBy('createdAt', descending: true).snapshots(includeMetadataChanges: true);
  }

  Future<void> selectCustomer() async {
    if (exporting) return;
    final search = TextEditingController();
    final found = await showModalBottomSheet<MapEntry<String, String>>(
      context: context, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (sheet, refresh) =>
        SafeArea(child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
          child: SizedBox(height: MediaQuery.sizeOf(sheet).height * .72, child: Column(children: [
            const Padding(padding: EdgeInsets.all(12), child: Text('اختيار عميل من سجل العملاء فقط', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(controller: search, autofocus: true,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ابحث باسم العميل'),
                onChanged: (_) => refresh(() {}))),
            Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: db.collection('customers').snapshots(),
              builder: (sheet, snapshot) {
                if (snapshot.hasError) return const Center(child: Text('تعذر تحميل العملاء'));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final needle = invoiceSearchText(search.text);
                final choices = snapshot.data!.docs.where((d) {
                  final name = (d.data()['name'] ?? '').toString().trim();
                  return vibIsCustomerAccountForWithdrawals(d.data()) &&
                    invoiceSearchText(name).contains(needle);
                }).toList()..sort((a,b) => (a.data()['name'] ?? '').toString()
                    .compareTo((b.data()['name'] ?? '').toString()));
                if (choices.isEmpty) return const Center(child: Text('لا يوجد عميل بهذا الاسم'));
                return ListView.builder(itemCount: choices.length, itemBuilder: (sheet, index) {
                  final doc = choices[index];
                  final name = (doc.data()['name'] ?? '').toString().trim();
                  return ListTile(title: Text(name), onTap: () =>
                    Navigator.pop(sheet, MapEntry(doc.id, name)));
                });
              },
            )),
          ])),
        )),
      ),
    );
    search.dispose();
    if (found != null && mounted) setState(() {
      customerId = found.key;
      customerName = found.value;
    });
  }

  InvoiceMovementReport buildReport(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> invoices,
      List<QueryDocumentSnapshot<Map<String, dynamic>>> returns,
      String id, String name) {
    List<Map<String, dynamic>> matches(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) =>
      docs.where((d) => visibleAfterReset(d.data()) && vibCustomerInvoiceMatches(id, name, d.data()))
        .map((d) => <String, dynamic>{...d.data(), 'id': d.id,
          'displayNumber': invoiceDisplayNumber('sales',
              (d.data()['sourceInvoiceId'] ?? d.id).toString(), d.data())}).toList();
    return summarizeInvoiceMovement(matches(invoices), from, to, type: 'sales', returns: matches(returns));
  }

  Future<void> shareReport() async {
    final id = customerId;
    final name = customerName;
    if (id == null || exporting) return;
    setState(() => exporting = true);
    try {
      final start = Timestamp.fromDate(movementReportBoundary(from));
      final end = Timestamp.fromDate(movementReportBoundary(to, next: true));
      final invoiceQuery = db.collection('sales').where('createdAt', isGreaterThanOrEqualTo: start)
          .where('createdAt', isLessThan: end).orderBy('createdAt', descending: true);
      final returnsQuery = db.collection('salesReturns').where('createdAt', isGreaterThanOrEqualTo: start)
          .where('createdAt', isLessThan: end).orderBy('createdAt', descending: true);
      final invoices = await invoiceQuery.get(const GetOptions(source: Source.server));
      final returns = await returnsQuery.get(const GetOptions(source: Source.server));
      if (invoices.metadata.isFromCache || returns.metadata.isFromCache ||
          invoices.metadata.hasPendingWrites || returns.metadata.hasPendingWrites) {
        throw StateError('انتظر اكتمال المزامنة قبل إرسال التقرير');
      }
      final report = buildReport(invoices.docs, returns.docs, id, name);
      if (report.rows.isEmpty && report.returns.isEmpty) throw StateError('لا توجد حركات لهذا العميل في الفترة');
      final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
      final bytes = await createCustomerSalesReportPdf(name, report, font);
      await Printing.sharePdf(bytes: bytes,
        filename: 'VIB-CUSTOMER-SALES-' + DateFormat('yyyyMMdd').format(from) + '-' +
          DateFormat('yyyyMMdd').format(to) + '.pdf');
    } catch (e) {
      if (mounted) await showInvoiceSaveProblem(context, '$e',
          title: 'تعذر إرسال تقرير مسحوبات العميل', button: 'رجوع للتقرير');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 3),
      child: SizedBox(width: double.infinity, child: OutlinedButton.icon(
        onPressed: exporting ? null : selectCustomer,
        icon: const Icon(Icons.person_search),
        label: Text(customerId == null ? 'اختر العميل' : customerName,
          maxLines: 1, overflow: TextOverflow.ellipsis)))),
    MovementPeriodControls(key: ValueKey(from.toIso8601String() + to.toIso8601String()),
      compact: true, from: from, to: to, enabled: !exporting,
      onConfirm: (first, last) => setState(() => setDates(first, last))),
    if (customerId == null) const Expanded(child: Center(child:
      Text('اختار اسم العميل والفترة عشان تظهر كل فواتيره ومسحوباته'))),
    if (customerId != null) Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: salesStream, builder: (context, saleSnapshot) {
        if (saleSnapshot.hasError) return const Center(child: Text('تعذر تحميل الفواتير'));
        if (!saleSnapshot.hasData) return const Center(child: CircularProgressIndicator());
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: returnsStream,
          builder: (context, returnSnapshot) {
            if (returnSnapshot.hasError) return const Center(child: Text('تعذر تحميل المرتجعات'));
            if (!returnSnapshot.hasData) return const Center(child: CircularProgressIndicator());
            final InvoiceMovementReport report;
            try {
              report = buildReport(saleSnapshot.data!.docs, returnSnapshot.data!.docs,
                customerId!, customerName);
            } catch (e) {
              return Center(child: Text('راجع بيانات التقرير: $e'));
            }
            final verified = !saleSnapshot.data!.metadata.isFromCache &&
              !saleSnapshot.data!.metadata.hasPendingWrites &&
              !returnSnapshot.data!.metadata.isFromCache &&
              !returnSnapshot.data!.metadata.hasPendingWrites;
            return Column(children: [
              Card(child: Padding(padding: const EdgeInsets.all(9), child: Column(children: [
                Text('عدد الفواتير: ' + report.rows.length.toString() +
                  ' • مرتجعات الفترة: ' + report.returnedCount.toString()),
                Text('إجمالي المسحوبات: ' + movementReportMoney(report.totalCents),
                  style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold)),
                Text('المرتجعات: ' + movementReportMoney(report.returnCents)),
                Text('صافي الحركة: ' + movementReportMoney(report.netCents),
                  style: const TextStyle(color: homeGold, fontWeight: FontWeight.bold)),
                Text('المدفوع المرتبط بالفواتير: ' + movementReportMoney(report.paidCents) +
                  ' • الباقي: ' + movementReportMoney(report.dueCents)),
                if (!verified) const Text('البيانات محلية؛ إرسال PDF متاح بعد المزامنة',
                  style: TextStyle(fontSize: 11,fontWeight:FontWeight.w700)),
              ]))),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
                child: SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: verified && !exporting && (report.rows.isNotEmpty || report.returns.isNotEmpty)
                    ? shareReport : null,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text(exporting ? 'جاري تجهيز PDF' : 'إرسال تقرير العميل PDF / واتساب')))),
              Expanded(child: report.rows.isEmpty ? Center(child:
                Text(report.returns.isEmpty ? 'لا توجد فواتير للعميل في الفترة' : 'لا توجد فواتير؛ توجد مرتجعات في الفترة')) :
                ListView.builder(itemCount: report.rows.length, itemBuilder: (context, index) {
                  final row = report.rows[index];
                  final items = vibCustomerInvoiceLines(row.data);
                  return Card(child: ExpansionTile(
                    title: Text('فاتورة ' + row.number + (row.data['status']=='cancelled' ? ' • ملغاة' : row.returned ? ' • مرتجعة بالكامل' : '')),
                    subtitle: Text(movementReportDate(row.date) + ' • ' + movementReportMoney(row.totalCents)),
                    children: [
                      for (final item in items) ListTile(
                        dense: true,
                        title: Text((item['productName'] ?? 'صنف غير مسمى').toString()),
                        subtitle: Text('كمية: ' + (item['quantity'] ?? 0).toString() +
                          ' • سعر: ' + (item['unitPrice'] ?? 0).toString()),
                        trailing: Text(((item['lineTotal'] as num?)?.toDouble() ??
                          (((item['quantity'] as num?) ?? 0) * ((item['unitPrice'] as num?) ?? 0)).toDouble())
                          .toStringAsFixed(2) + ' ج.م')),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text('المدفوع: ' + movementReportMoney(row.paidCents) +
                          ' • الباقي: ' + movementReportMoney(row.dueCents))),
                      TextButton.icon(onPressed: () => showInvoiceOverview(context, 'sales', row.id),
                        icon: const Icon(Icons.receipt_long), label: const Text('عرض الفاتورة')),
                    ],
                  ));
                })),
              if (report.returns.isNotEmpty) Padding(padding: const EdgeInsets.all(6),
                child: Text('مرتجعات الفترة: ' + report.returns.map((r) =>
                  r.number + ' (' + movementReportMoney(r.totalCents) + ')').join(' • '),
                  maxLines: 2, overflow: TextOverflow.ellipsis)),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                child: Text('السندات العامة غير الموزعة على الفواتير ليست ضمن المدفوع.',
                  style: TextStyle(fontSize: 10,fontWeight:FontWeight.w700), textAlign: TextAlign.center)),
            ]);
          });
      })),
  ]);
}

// A4 reports use the approved digital sales-invoice palette and page geometry.
class _VibGoldReportLayout {
  static const black = PdfColor.fromInt(0xFF080808);
  static const panel = PdfColor.fromInt(0xFF151515);
  static const alternate = PdfColor.fromInt(0xFF1E1E1E);
  static const goldInk = PdfColor.fromInt(0xFFFFD655);
  static const border = PdfColor.fromInt(0xFF76602C);
  final pw.Font font, boldFont;
  final pw.ImageProvider? logo;
  final Map<String,dynamic> branding;
  _VibGoldReportLayout(this.font, this.boldFont, this.logo, this.branding);

  static Future<_VibGoldReportLayout> load(pw.Font font) async {
    final boldFont = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'));
    Map<String,dynamic> branding = {};
    try {
      if (Firebase.apps.isNotEmpty) {
        branding = (await db.collection('settings').doc('invoiceBranding')
          .get(const GetOptions(source: Source.cache))).data() ?? {};
        if (branding.isEmpty) {
          branding = (await db.collection('settings').doc('main')
            .get(const GetOptions(source: Source.cache))).data() ?? {};
        }
      }
    } catch (_) {}
    pw.ImageProvider? logo;
    try {
      final custom = base64Decode('${branding['logoBase64'] ?? ''}');
      if (custom.isNotEmpty) logo = pw.MemoryImage(custom);
    } catch (_) {}
    if (logo == null) {
      final bytes = await rootBundle.load('assets/vip-logo.png');
      logo = pw.MemoryImage(bytes.buffer.asUint8List(bytes.offsetInBytes,bytes.lengthInBytes));
    }
    return _VibGoldReportLayout(font,boldFont,logo,branding);
  }

  String setting(String key) => '${branding[key] ?? ''}'.trim();
  pw.PageTheme get pageTheme => pageThemeFor(PdfPageFormat.a4);
  pw.PageTheme pageThemeFor(PdfPageFormat format) => pw.PageTheme(
    pageFormat: format,
    margin: const pw.EdgeInsets.fromLTRB(30,30,30,33),
    textDirection: pw.TextDirection.rtl,
    theme: pw.ThemeData.withFont(base: font, bold: boldFont),
    buildBackground: (_) => pw.FullPage(ignoreMargins:true, child:pw.Container(
      color:black,padding:const pw.EdgeInsets.all(14),
      child:pw.Container(decoration:pw.BoxDecoration(
        border:pw.Border.all(color:border,width:1))))));

  pw.Widget text(String value,{double size=12,PdfColor color=PdfColors.white,
      pw.TextAlign align=pw.TextAlign.right,bool numeric=false}) => pw.Directionality(
    textDirection:numeric?pw.TextDirection.ltr:pw.TextDirection.rtl,
    child:pw.Text(value,textAlign:align,
      style:pw.TextStyle(fontSize:size,color:color,fontWeight:pw.FontWeight.bold)));

  pw.Widget divider()=>pw.Container(height:1.2,color:goldInk);

  pw.Widget heading(String title, {String subtitle='', String period='',bool showVibName=false}) {
    final company = setting('companyName').replaceAll('VIP','VIB');
    final defaultBrand = company.isEmpty || company=='VIB للتجارة والتوزيع';
    return pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(
        crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
        if(logo!=null)pw.Container(width:66,height:66,child:pw.Image(logo!,fit:pw.BoxFit.contain)),
        pw.SizedBox(width:12),
        if(showVibName) pw.Container(width:154,
          child:text('VIB ALAA ELGNDY',size:12,color:goldInk,
            numeric:true,align:pw.TextAlign.center)),
        if(showVibName) pw.SizedBox(width:8),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
          text(defaultBrand?'علاء الجندي':company,size:23,color:goldInk),
          if(defaultBrand)text('للتجارة والتوزيع',size:13),
          if(setting('address').isNotEmpty)text(setting('address'),size:10),
          if(setting('phone').isNotEmpty)text(setting('phone'),size:10,numeric:true),
          if(setting('taxNumber').isNotEmpty)text('البطاقة الضريبية: ${setting('taxNumber')}',size:9,color:goldInk),
          if(setting('commercialRegister').isNotEmpty)text('السجل التجاري: ${setting('commercialRegister')}',size:9,color:goldInk),
        ]))
      ])),
      pw.SizedBox(height:8),divider(),pw.SizedBox(height:7),
      text(title,size:20,color:goldInk),
      if(subtitle.isNotEmpty)text(subtitle,size:13),
      if(period.isNotEmpty)text(period,size:11),
      pw.SizedBox(height:9),
    ]);
  }

  pw.Widget footer(pw.Context context)=>pw.Column(children:[
    divider(),pw.SizedBox(height:5),
    text('شكراً لتعاملكم معنا',color:goldInk,size:10,align:pw.TextAlign.center),
    text('صفحة ${context.pageNumber} / ${context.pagesCount}',size:8,align:pw.TextAlign.center),
  ]);

  pw.Widget summary(String label,String value,{bool highlight=false})=>pw.Container(
    padding:const pw.EdgeInsets.symmetric(horizontal:10,vertical:6),
    decoration:pw.BoxDecoration(color:highlight?goldInk:panel,
      border:pw.Border(bottom:pw.BorderSide(color:border,width:.5))),
    child:pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(children:[
      pw.Expanded(child:text(value,numeric:false,align:pw.TextAlign.left,
        size:highlight?16:12,color:highlight?black:goldInk)),
      pw.SizedBox(width:8),
      pw.Expanded(flex:2,child:text(label,size:highlight?14:12,color:highlight?black:PdfColors.white)),
    ])));

  pw.Table table(List<String> headers,List<double> widths,List<List<String>> rows,
      {Set<int> numeric=const <int>{},Set<int> amounts=const <int>{}}) {
    pw.Widget cell(String value,int i,{bool head=false})=>pw.Padding(
      padding:pw.EdgeInsets.symmetric(horizontal:4,vertical:head?8:7),
      child:text(value,size:head?10:10.5,color:head?black:amounts.contains(i)?goldInk:PdfColors.white,
        numeric:!head&&numeric.contains(i),align:head||numeric.contains(i)?pw.TextAlign.center:pw.TextAlign.right));
    return pw.Table(
      columnWidths:{for(var i=0;i<widths.length;i++)i:pw.FlexColumnWidth(widths[i])},
      border:pw.TableBorder.all(color:border,width:.45),
      children:[
        pw.TableRow(repeat:true,decoration:const pw.BoxDecoration(color:goldInk),
          children:[for(var i=0;i<headers.length;i++)cell(headers[i],i,head:true)]),
        for(var r=0;r<rows.length;r++)pw.TableRow(
          decoration:pw.BoxDecoration(color:r.isEven?panel:alternate),
          children:[for(var i=0;i<headers.length;i++)cell(rows[r][i],i)]),
      ]);
  }
}

Future<Uint8List> createCustomerSalesReportPdf(
    String customerName, InvoiceMovementReport report, pw.Font font) async {
  final pdf = pw.Document();
  final layout = await _VibGoldReportLayout.load(font);
  final period = 'من ' + DateFormat('dd/MM/yyyy').format(report.from) + ' إلى ' + DateFormat('dd/MM/yyyy').format(report.to);
  String money(num value) => NumberFormat('#,##0.00','en_US').format(value);
  pw.Table itemTable(Map<String,dynamic> data) {
    final items = vibCustomerInvoiceLines(data);
    return layout.table(['الإجمالي','سعر الوحدة','الكمية','اسم الصنف','م'],
      [1.25,1.2,.65,2.4,.4],[
        for(var i=0;i<items.length;i++)[
          money((items[i]['lineTotal'] as num?) ??
            (((items[i]['quantity'] as num?) ?? 0) * ((items[i]['unitPrice'] as num?) ?? 0))),
          money((items[i]['unitPrice'] as num?) ?? 0),
          '${items[i]['quantity'] ?? 0}',
          '${items[i]['productName'] ?? 'صنف غير مسمى'}',
          '${i+1}',
        ],
      ],numeric:{0,1,2,4},amounts:{0});
  }
  final note = layout.text('المدفوع مرتبط بالفواتير فقط؛ السندات العامة لا توزع تلقائيًا.',
      size:9,color:_VibGoldReportLayout.goldInk);
  pdf.addPage(pw.MultiPage(
    pageTheme:layout.pageTheme,maxPages:1000,
    header:(context)=>layout.heading('تقرير مسحوبات عميل',
      subtitle:'العميل: '+customerName,period:period),
    footer:layout.footer,
    build: (_) => [
      layout.summary('عدد الفواتير',report.rows.length.toString()),
      layout.summary('إجمالي المسحوبات',movementReportMoney(report.totalCents)),
      layout.summary('المرتجعات',movementReportMoney(report.returnCents)),
      layout.summary('صافي الحركة',movementReportMoney(report.netCents),highlight:true),
      pw.SizedBox(height:12),
      // Individual invoice sections remain separate; only their PDF presentation changes.
      for (var i=0;i<report.rows.length;i++) ...[
        if(i>0)pw.NewPage(),
        layout.text('فاتورة '+report.rows[i].number+' | '+movementReportDate(report.rows[i].date)+
          (report.rows[i].data['status']=='cancelled'?' | ملغاة':report.rows[i].returned?' | مرتجعة بالكامل':''),
          size:14,color:_VibGoldReportLayout.goldInk),
        pw.SizedBox(height:5),itemTable(report.rows[i].data),pw.SizedBox(height:8),
        layout.summary('إجمالي الفاتورة',movementReportMoney(report.rows[i].totalCents)),
        layout.summary('المدفوع',movementReportMoney(report.rows[i].paidCents)),
        layout.summary('الباقي من الفاتورة',movementReportMoney(report.rows[i].dueCents),highlight:true),
        pw.SizedBox(height:9),
      ],
      if(report.returns.isNotEmpty) ...[
        if(report.rows.isNotEmpty)pw.NewPage(),
        layout.text('المرتجعات خلال الفترة',size:16,color:_VibGoldReportLayout.goldInk),
        for(var i=0;i<report.returns.length;i++) ...[
          if(i>0)pw.NewPage(),
          layout.text('مرتجع فاتورة '+report.returns[i].number+' | '+movementReportDate(report.returns[i].date),
            size:14,color:_VibGoldReportLayout.goldInk),
          pw.SizedBox(height:5),itemTable(report.returns[i].data),
          layout.summary('إجمالي المرتجع',movementReportMoney(report.returns[i].totalCents),highlight:true),
          pw.SizedBox(height:8),
        ],
      ],
      note,
    ]));
  return pdf.save();
}
