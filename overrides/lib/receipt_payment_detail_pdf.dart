part of 'main.dart';

// A4 and thermal payment reports must use exactly the ReceiptDayReport
// already filtered and re-confirmed by the screen's print action.
Future<Uint8List> createVibCustomerPaymentDetailPdf(
  DateTime from, ReceiptDayReport report, pw.Font font,
  {required bool owner, required bool thermal, DateTime? to,
   required bool suppliers,bool showBalances=false,int? currentBalanceCents}) async {
  initializeChequeTimeZones();
  final pdf = pw.Document();
  final logoData = await rootBundle.load('assets/vip-logo.png');
  final logo = pw.MemoryImage(logoData.buffer.asUint8List(
      logoData.offsetInBytes, logoData.lengthInBytes));
  final parties = suppliers ? 'الموردين' : 'العملاء';
  final single = report.customers.length == 1 ? report.customers.single : null;
  final title = suppliers ? 'تقرير حركة سداد المورد' : 'تقرير حركة سداد العميل';
  final reportTitle = single == null ? 'تقرير حركة سداد ' + parties : title;
  final period = 'من ' + DateFormat('dd/MM/yyyy').format(from) +
      ' إلى ' + DateFormat('dd/MM/yyyy').format(to ?? from);
  final entries = <Map<String, dynamic>>[
    for (final customer in report.customers)
      for (final receipt in customer.receipts) receipt,
  ];
  entries.sort((a, b) {
    final left = receiptEffectiveTimestamp(a)?.millisecondsSinceEpoch ?? 0;
    final right = receiptEffectiveTimestamp(b)?.millisecondsSinceEpoch ?? 0;
    return left.compareTo(right);
  });
  String amount(Map<String, dynamic> row) =>
      receiptReportMoney(((row['amount'] as num) * 100).round());
  String details(Map<String, dynamic> row) {
    final method = (row['paymentMethod'] ?? '').toString().trim();
    final note = (row['note'] ?? '').toString().trim();
    if (method.isEmpty) return note.isEmpty ? '-' : note;
    if (note.isEmpty || note == method) return method;
    return method + ' - ' + note;
  }
  String issued(Map<String, dynamic> row) =>
      receiptReportStamp(row, to ?? from);
  final displayCount = report.receiptCount.toString() +
      (suppliers ? ' سند صرف' : ' عملية سداد');
  final total = receiptReportMoney(report.totalCents);
  final balanceSummary=showBalances&&!suppliers?vibPaymentBalanceSummary(report,currentCents:currentBalanceCents):null;
  String rowDetails(Map<String,dynamic> row)=>details(row)+
    (showBalances&&!suppliers&&row['paymentSource']!='invoice'?
      '\nالرصيد بعد السداد: '+vibReportBalanceText(vibRecordedPaymentBalance(row,before:false)):'');

  if (thermal) {
    // Bound each raster's height. The existing 80mm transport sends all
    // pages continuously, preserving rows and the single final total.
    pw.Widget line(String value, {bool strong = false, double size = 9}) =>
      pw.Text(value, textAlign: pw.TextAlign.right,
        style: pw.TextStyle(font: font, fontSize: size,
          fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal));
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat(80 * PdfPageFormat.mm,
        250 * PdfPageFormat.mm, marginAll: 3 * PdfPageFormat.mm),
      maxPages: 1000,
      theme: pw.ThemeData.withFont(base: font, bold: font),
      textDirection: pw.TextDirection.rtl,
      build: (_) => [
          pw.Center(child: pw.Image(logo, width: 38, height: 38)),
          pw.SizedBox(height: 4),
          pw.Center(child: line('VIB للتجارة والتوزيع', strong: true, size: 12)),
          pw.Center(child: line(reportTitle, strong: true, size: 11)),
          if (single != null) line((suppliers ? 'المورد: ' : 'العميل: ') + single.name,
              strong: true, size: 10),
          line(period),
          line(displayCount), pw.Divider(),
          for (var i = 0; i < entries.length; i++) ...[
            line((i + 1).toString() + ' - ' + issued(entries[i]) +
              '     ' + amount(entries[i]), strong: true),
            line((entries[i]['paymentSource'] == 'invoice' ? 'رقم الفاتورة: ' : 'رقم السند: ') + receiptDisplayNumber(entries[i])),
            if (single == null) line((suppliers ? 'المورد: ' : 'العميل: ') +
                (entries[i]['customerName'] ?? 'غير مسجل').toString()),
            line('البيان: ' + details(entries[i])),
            if(showBalances&&!suppliers&&entries[i]['paymentSource']!='invoice')
              line('الرصيد بعد السداد: '+vibReportBalanceText(vibRecordedPaymentBalance(entries[i],before:false))),
            pw.Divider(height: 7),
          ],
          line('إجمالي السداد: ' + total, strong: true, size: 12),
          if(balanceSummary!=null)...[
            pw.Divider(),
            line('الرصيد قبل أول سداد: '+vibReportBalanceText(balanceSummary.beforeCents),strong:true),
            line('الرصيد بعد آخر سداد (وقت السند): '+vibReportBalanceText(balanceSummary.afterCents),strong:true),
            line('إجمالي المديونية الحالية: '+vibReportBalanceText(balanceSummary.currentCents),strong:true,size:12),
          ],
        ],
    ));
    return pdf.save();
  }

  const navy = PdfColor.fromInt(0xFF17283D);
  const pale = PdfColor.fromInt(0xFFF3F5F8);
  const grid = PdfColor.fromInt(0xFFADB7C4);
  pw.Widget cell(String value, {bool head = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 6),
    child: pw.Text(value, textAlign: pw.TextAlign.center,
      style: pw.TextStyle(font: font, fontSize: head ? 9.3 : 9.2,
        fontWeight: head ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: head ? PdfColors.white : PdfColors.black)),
  );
  pdf.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    maxPages: 1000,
    margin: const pw.EdgeInsets.fromLTRB(22, 24, 22, 26),
    theme: pw.ThemeData.withFont(base: font, bold: font),
    textDirection: pw.TextDirection.rtl,
    footer: (ctx) => pw.Center(child: pw.Text(
      'صفحة ' + ctx.pageNumber.toString() + ' من ' +
        ctx.pagesCount.toString(), style: pw.TextStyle(font: font, fontSize: 9))),
    build: (_) => [
      pw.Center(child: pw.Column(children: [
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
            pw.Text('تاريخ الطباعة: ' +
              DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()),
              style: pw.TextStyle(font: font, fontSize: 9)),
            pw.Image(logo, width: 48, height: 48),
            pw.Text('VIB للتجارة والتوزيع', style: pw.TextStyle(font: font,
              fontSize: 14, color: navy, fontWeight: pw.FontWeight.bold)),
          ]),
        pw.SizedBox(height: 9),
        pw.SizedBox(height: 5),
        pw.Text(reportTitle, style: pw.TextStyle(font: font,
          fontSize: 16, fontWeight: pw.FontWeight.bold)),
        if (single != null) ...[
          pw.SizedBox(height: 5),
          pw.Text((suppliers ? 'المورد: ' : 'العميل: ') + single.name,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(font: font, fontSize: 14,
              fontWeight: pw.FontWeight.bold)),
        ],
        pw.SizedBox(height: 5),
        pw.Text(period, style: pw.TextStyle(font: font, fontSize: 11)),
      ])),
      pw.SizedBox(height: 12),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        decoration: pw.BoxDecoration(color: pale, border: pw.Border.all(color: grid)),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(displayCount, style: pw.TextStyle(font: font, fontSize: 12)),
            pw.Text('إجمالي السداد: ' + total,
              style: pw.TextStyle(font: font, fontSize: 12,
                fontWeight: pw.FontWeight.bold)),
          ]),
      ),
      pw.SizedBox(height: 13),
      pw.Table(
        border: pw.TableBorder.all(color: grid, width: .5),
        columnWidths: {
          0: const pw.FlexColumnWidth(1.12),
          1: const pw.FlexColumnWidth(2.4),
          2: const pw.FlexColumnWidth(1.45),
          3: const pw.FlexColumnWidth(1.65),
          4: const pw.FlexColumnWidth(1.58),
          5: const pw.FlexColumnWidth(.4),
        },
        children: [
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: navy),
            children: [
              cell('المبلغ', head: true),
              cell('بيان الدفعة', head: true),
              cell(suppliers ? 'المورد' : 'العميل', head: true),
              cell(suppliers ? 'رقم سند الصرف' : 'رقم الفاتورة / السند', head: true),
              cell('التاريخ والوقت', head: true),
              cell('م', head: true),
            ],
          ),
          for (var i = 0; i < entries.length; i++)
            pw.TableRow(
              decoration: i.isOdd ? const pw.BoxDecoration(color: pale) : null,
              children: [
                cell(amount(entries[i])),
                cell(rowDetails(entries[i])),
                cell((entries[i]['customerName'] ?? 'غير مسجل').toString()),
                cell(receiptDisplayNumber(entries[i])),
                cell(issued(entries[i])),
                cell((i + 1).toString()),
              ],
            ),
        ],
      ),
      pw.SizedBox(height: 12),
      pw.Container(
        alignment: pw.Alignment.centerLeft,
        child: pw.Text('إجمالي السداد النهائي: ' + total, style: pw.TextStyle(
          font: font, fontSize: 15, color: PdfColors.red700,
          fontWeight: pw.FontWeight.bold)),
      ),
      if(balanceSummary!=null)...[
        pw.SizedBox(height:8),
        pw.Text('الرصيد قبل أول سداد: '+vibReportBalanceText(balanceSummary.beforeCents),style:pw.TextStyle(font:font,fontSize:11,fontWeight:pw.FontWeight.bold)),
        pw.Text('الرصيد بعد آخر سداد (وقت السند): '+vibReportBalanceText(balanceSummary.afterCents),style:pw.TextStyle(font:font,fontSize:11,fontWeight:pw.FontWeight.bold)),
        pw.Container(padding:const pw.EdgeInsets.all(8),color:const PdfColor.fromInt(0xFFFFD655),
          child:pw.Text('إجمالي المديونية الحالية: '+vibReportBalanceText(balanceSummary.currentCents),
            style:pw.TextStyle(font:font,fontSize:13,fontWeight:pw.FontWeight.bold))),
      ],
    ],
  ));
  return pdf.save();
}


// Digital copy uses the VIB invoice palette and the stored receipt snapshot.
// The original lighter print path remains separate.
Future<Uint8List> createVibGoldDigitalReceipt({
  required pw.Font font, required pw.ImageProvider? logo,
  required Map<String,dynamic> brand, required String company,
  required String number, required String date, required Map<String,dynamic> data,
  required double before, required double paid, required double after,
}) async {
  const black=PdfColor.fromInt(0xFF080808), panel=PdfColor.fromInt(0xFF151515),
    alternate=PdfColor.fromInt(0xFF1E1E1E), goldInk=PdfColor.fromInt(0xFFFFD655),
    border=PdfColor.fromInt(0xFF76602C), white=PdfColors.white,
    highlight=PdfColor.fromInt(0xFF302919);
  pw.Font boldFont=font;
  try { boldFont=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf')); } catch (_) {}
  final pdf=pw.Document();
  String value(String key)=>'${brand[key]??''}'.trim();
  pw.Widget text(String v,{double size=12,PdfColor color=white,
      pw.TextAlign align=pw.TextAlign.right,bool numeric=false}) =>
    pw.Directionality(textDirection:numeric?pw.TextDirection.ltr:pw.TextDirection.rtl,
      child:pw.Text(v,textAlign:align,style:pw.TextStyle(
        fontSize:size,color:color,fontWeight:pw.FontWeight.bold)));
  pw.Widget divider()=>pw.Container(height:1.2,color:goldInk);
  pw.Widget cell(String v,{bool heading=false,bool amount=false,bool total=false}) =>
    pw.Padding(padding:const pw.EdgeInsets.symmetric(horizontal:12,vertical:12),
      child:text(v,size:heading?13:total?17:14,
        color:heading?black:amount?goldInk:white,
        align:amount?pw.TextAlign.left:pw.TextAlign.right,numeric:amount&&!heading));
  pw.TableRow row(String label,double amount,{bool last=false,bool alt=false}) =>
    pw.TableRow(decoration:pw.BoxDecoration(color:last?highlight:alt?alternate:panel),
      children:[cell(vibVoucherMoney(amount),amount:true,total:last),cell(label,total:last)]);
  final beforeLabel=before<0?'رصيد دائن للعميل قبل السداد':'إجمالي المديونية قبل السداد';
  final afterLabel=after<0?accountBalanceLabel(after,supplier:false):
    after==0?'الحساب متعادل':'صافي الرصيد المتبقي على العميل';
  final defaultBrand=company=='VIB للتجارة والتوزيع';
  final contact=[if(value('phone').isNotEmpty)value('phone'),
    if(value('phone2').isNotEmpty)value('phone2')].join('  /  ');
  final body=<pw.Widget>[
    pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(
      crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
        if(logo!=null) pw.SizedBox(width:78,height:78,child:pw.Image(logo,fit:pw.BoxFit.contain))
        else pw.SizedBox(width:78,child:text('VIB',size:28,color:goldInk,numeric:true)),
        pw.SizedBox(width:14),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
          text(defaultBrand?'VIB ALAA ELGNDY':company,size:23,color:goldInk,numeric:defaultBrand),
          if(defaultBrand) text('علاء الجندي للتجارة والتوزيع',size:14),
          if(value('address').isNotEmpty)text(value('address'),size:10),
          if(contact.isNotEmpty)text(contact,size:10,numeric:true),
          if(value('taxNumber').isNotEmpty)text('البطاقة الضريبية: ${value('taxNumber')}',size:9,color:goldInk),
          if(value('commercialRegister').isNotEmpty)text('السجل التجاري: ${value('commercialRegister')}',size:9,color:goldInk),
        ])),
      ])),
    pw.SizedBox(height:12),divider(),pw.SizedBox(height:14),
    pw.Container(padding:const pw.EdgeInsets.symmetric(horizontal:12,vertical:12),
      decoration:pw.BoxDecoration(color:goldInk,borderRadius:pw.BorderRadius.circular(5)),
      child:text('سند قبض رقم $number',size:22,color:black,align:pw.TextAlign.center)),
    pw.SizedBox(height:12),
    pw.Container(padding:const pw.EdgeInsets.all(12),
      decoration:pw.BoxDecoration(color:panel,border:pw.Border.all(color:border,width:.7)),
      child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
        pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(children:[
          pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
            text('التاريخ',size:10,color:goldInk),text(date,size:15,numeric:true),
          ])),pw.SizedBox(width:15),
          pw.Expanded(flex:2,child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
            text('استلمنا من العميل',size:10,color:goldInk),
            text('${data['customerName']??'غير مسجل'}',size:16),
          ])),
        ])),
        if('${data['customerPhone']??''}'.trim().isNotEmpty) ...[
          pw.SizedBox(height:6),text('رقم الهاتف: ${data['customerPhone']}',size:11),
        ],
      ])),
    pw.SizedBox(height:18),
    pw.Table(columnWidths:{0:const pw.FlexColumnWidth(1.1),1:const pw.FlexColumnWidth(2)},
      border:pw.TableBorder.all(color:border,width:.5),
      children:[
        pw.TableRow(repeat:true,decoration:const pw.BoxDecoration(color:goldInk),
          children:[cell('المبلغ بالجنيه',heading:true),cell('البيان',heading:true)]),
        row(beforeLabel,before.abs()),
        row('المبلغ المسدد',paid,alt:true),
        row(afterLabel,after.abs(),last:true),
      ]),
    pw.SizedBox(height:8),text('العملة: جنيه مصري',color:goldInk,size:10),
    pw.SizedBox(height:12),
    text('طريقة الدفع: ${data['paymentMethod']??'نقدي'}',size:12),
    if('${data['note']??''}'.trim().isNotEmpty)...[
      pw.SizedBox(height:8),text('البيان: ${data['note']}',size:12),
    ],
    pw.SizedBox(height:28),
    pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(children:[
      pw.Expanded(child:text('ختم الشركة',size:12,color:goldInk,align:pw.TextAlign.left)),
      pw.Expanded(child:text('إدارة الحسابات',size:12,color:goldInk)),
    ])),
  ];
  pdf.addPage(pw.MultiPage(
    pageTheme:pw.PageTheme(pageFormat:PdfPageFormat.a4,
      margin:const pw.EdgeInsets.fromLTRB(30,30,30,33),
      textDirection:pw.TextDirection.rtl,
      theme:pw.ThemeData.withFont(base:font,bold:boldFont),
      buildBackground:(_)=>pw.FullPage(ignoreMargins:true,child:pw.Container(
        color:black,padding:const pw.EdgeInsets.all(14),
        child:pw.Container(decoration:pw.BoxDecoration(border:pw.Border.all(color:border,width:1)))))),
    maxPages:100,
    header:(context)=>context.pageNumber==1?pw.SizedBox():pw.Column(children:[
      text('سند قبض رقم $number',size:14,color:goldInk),pw.SizedBox(height:5),divider(),pw.SizedBox(height:7),
    ]),
    footer:(_)=>pw.Column(children:[divider(),pw.SizedBox(height:7),
      text('خالص الشكر والتقدير',color:goldInk,size:11,align:pw.TextAlign.center),
    ]),build:(_)=>body,
  ));
  return pdf.save();
}
