part of 'main.dart';

// A 5-column thermal row shares exactly the saved line's values; the final
// cell is the running line number, rendered in the rightmost column.
List<String> vibThermalInvoiceItemCells({
  required int zeroBasedIndex,
  required String total,
  required String price,
  required String quantity,
  required String name,
}) => [total, price, quantity, name, '${zeroBasedIndex + 1}'];

// 80mm receipt: invoice amounts are historical/linked to this invoice.
// The separate server-confirmed customer balance is the current account
// including general receipts and advances; never subtract them a second time.
List<({String label, String value, bool highlight})> vibCompactThermalSaleSummary({
  required Map<String,dynamic> data,
  required num gross,
  required num discount,
  required ({String label,num? amount})? currentCustomerBalance,
}) {
  int? cents(dynamic value) => value is num && value.isFinite ? (value*100).round() : null;
  String money(int value) => (value/100).toStringAsFixed(2);
  final total = cents(data['total']);
  final savedDue = cents(data['due']);
  final originalPaid = cents(data['paid']) ?? (total != null && savedDue != null ? total-savedDue : null);
  final linked = cents(data['receiptPaid']) ?? 0;
  final returned = cents(data['partialReturnTotal']) ?? 0;
  final cashRefund = cents(data['partialCashRefund']) ?? 0;
  final debtReduction = cents(data['partialDebtReduction']) ?? 0;
  final historical = data['status']=='cancelled' || data['status']=='returned';
  final anonymous = '${data['customerId']??''}'.trim().isEmpty &&
      '${data['customerName']??''}'.trim().isEmpty;
  final previous = cents(data['customerPreviousBalance']) ?? (anonymous ? 0 : null);
  final netTotal = total == null ? null : historical ? total : total-returned;
  final netPaid = originalPaid == null ? null : historical ? originalPaid : originalPaid+linked-cashRefund;
  final openingDue = savedDue ?? (total != null && originalPaid != null ? total-originalPaid : null);
  final remaining = openingDue == null ? null : openingDue-linked-debtReduction;
  final paidStatus = historical ? 'وقت البيع' : remaining == null || netPaid == null
      ? 'غير مؤكد' : remaining<=0 ? 'كلي' : netPaid>0 ? 'جزئي' : 'لم يتم';
  final debtBefore = netTotal != null && previous != null ? previous+netTotal : null;
  final historicalAfter = debtBefore != null && netPaid != null ? debtBefore-netPaid : null;
  final rows = <({String label,String value,bool highlight})>[];
  void add(String label,int? amount,{bool highlight=false,bool unavailable=false}) {
    rows.add((label:label,value:amount==null?(unavailable?'غير متاح':'غير مسجل'):money(amount),highlight:highlight));
  }
  // Optional adjustments are shown only if present and before the four
  // requested settlement rows. No extra zero-discount or zero-return rows.
  if ((cents(discount)??0)>0) {
    add('قيمة الخصم',cents(discount));
  }
  if (!historical && returned>0) {
    add('قيمة المرتجع',returned);
  }
  add(debtBefore!=null && debtBefore<0 ? 'إجمالي رصيد لصالحكم' : historical ? 'إجمالي الدين وقت البيع' : 'إجمالي الدين',debtBefore?.abs());
  add(previous!=null && previous<0 ? 'السابق لصالحكم' : 'السابق طرفكم',previous?.abs());
  add('التسديد ($paidStatus)',netPaid);
  // A linked receipt reduces this invoice; general receipts affect the account
  // only. A fresh signed server balance is authoritative, never the old saved
  // customerBalanceAfter and never a negative amount labeled as debt.
  if (currentCustomerBalance != null && currentCustomerBalance.amount != null) {
    final raw=cents(currentCustomerBalance.amount)!;
    final credit=currentCustomerBalance.label=='رصيد لصالح العميل حاليًا';
    final signed=credit?-raw:raw;
    final different=historicalAfter!=null && signed!=historicalAfter;
    final label=historical ? 'الرصيد الحالي'
        : 'الإجمالي بعد تنزيل الدفعة${different?' (الحالي)':''}';
    add(credit?'$label - لصالحكم':label,raw.abs(),highlight:true);
  } else if (historical) {
    add('الرصيد الحالي',null,highlight:true,unavailable:true);
  } else {
    // If the server is unavailable, label the calculated sale-time remainder,
    // never pretend that the historical calculation is a verified current debt.
    final label='الإجمالي بعد تنزيل الدفعة${currentCustomerBalance!=null?' (وقت الفاتورة)':''}';
    add(historicalAfter!=null && historicalAfter<0?'$label - لصالحكم':label,
        historicalAfter?.abs(),highlight:true,unavailable:true);
  }
  return rows;
}

// Only server-confirmed customer balances are shown as current. An invoice
// snapshot is historical and cannot account for subsequent receipts or sales.
Future<({String label, num? amount})?> invoiceCurrentCustomerBalanceSummary({
  required bool isSale,
  required Map<String, dynamic> data,
  required Future<num?> Function(String customerId) readBalance,
}) async {
  if (!isSale) return null;
  final customerId = data['customerId'] is String
      ? (data['customerId'] as String).trim() : '';
  final customerName = '${data['customerName'] ?? ''}'.trim();
  if (customerId.isEmpty && customerName.isEmpty) return null;
  const unavailable = (label: 'رصيد العميل الحالي', amount: null);
  if (customerId.isEmpty || data['localUnconfirmed'] == true ||
      data['status'] == 'pending') return unavailable;
  try {
    final balance = await readBalance(customerId).timeout(const Duration(seconds: 8));
    if (balance == null || !balance.isFinite) return unavailable;
    final rounded = (balance * 100).round() / 100;
    return rounded < 0
        ? (label: 'رصيد لصالح العميل حاليًا', amount: rounded.abs())
        : (label: 'إجمالي مديونية العميل الحالية', amount: rounded);
  } catch (_) {
    // Never substitute the old customerBalanceAfter or cache for live debt.
    // A historical invoice can still be printed while the server is unavailable.
    return unavailable;
  }
}

Future<num?> _readInvoiceCustomerBalance(String customerId) async {
  final snapshot = await db.collection('customers').doc(customerId)
      .get(const GetOptions(source: Source.server));
  if (!snapshot.exists || snapshot.metadata.isFromCache ||
      snapshot.metadata.hasPendingWrites) return null;
  final balance = snapshot.data()?['balance'];
  return balance is num && balance.isFinite ? balance : null;
}

// Shared VIB invoice, with a vector wordmark and angled settlement cards.
Future<Uint8List> createStyledA4InvoicePdf({
  required pw.Font font,
  pw.Font? boldFont,
  required pw.ImageProvider logo,
  required bool isSale,
  required String number,
  required String barcode,
  required Map<String, dynamic> data,
  required List<Map<String, dynamic>> items,
  required String company,
  required String address,
  required String taxNumber,
  required String commercialRegister,
  required List<String> phones,
  required String footer,
  required num? supplierBalance,
  required bool liveSupplierBalance,
  String paper = 'a4',
  Future<num?> Function(String customerId)? readCustomerBalance,
}) async {
  final currentCustomerBalance = await invoiceCurrentCustomerBalanceSummary(
    isSale: isSale, data: data, readBalance: readCustomerBalance ?? _readInvoiceCustomerBalance);
  final thermal = paper != 'a4', narrow = paper == '58';
  final compact80 = paper == '80';
  const black = PdfColor.fromInt(0xFF080808);
  const gold = PdfColor.fromInt(0xFFD4AF37);
  const pale = PdfColor.fromInt(0xFFFFFBF0);
  const line = PdfColor.fromInt(0xFFD8C59A);
  final pdf = pw.Document();
  String money(num value) => value.toStringAsFixed(2);
  double numValue(dynamic value) => (value as num?)?.toDouble() ?? 0;
  pw.Widget txt(
    String value, {
    double size = 9,
    bool bold = false,
    PdfColor color = PdfColors.black,
    pw.TextAlign align = pw.TextAlign.right,
  }) => pw.Text(
    value,
    textAlign: align,
    style: pw.TextStyle(
      fontSize: thermal ? (narrow ? size * .85 : size * 1.2) : size,
      fontWeight: (bold || (thermal && size >= 8)) ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color,
    ),
  );
  pw.Widget centered(
    String value, {
    double size = 9,
    bool bold = false,
    PdfColor color = PdfColors.black,
    bool numeric = false,
  }) {
    final child = txt(
      value,
      size: size,
      bold: bold,
      color: color,
      align: pw.TextAlign.center,
    );
    return pw.Directionality(
      textDirection: numeric ? pw.TextDirection.ltr : pw.TextDirection.rtl,
      child: child,
    );
  }

  final title = isSale ? (data['localUnconfirmed']==true ? 'فاتورة مبيعات — مؤقتة' : 'فاتورة مبيعات') : 'فاتورة مشتريات';
  final partyName = '${data[isSale ? 'customerName' : 'supplierName'] ?? ''}'
      .trim();
  final partyPhone = '${data[isSale ? 'customerPhone' : 'supplierPhone'] ?? ''}'
      .trim();
  final reference = '${data['invoiceNumber'] ?? ''}'.trim();
  final total = numValue(data['total']);
  final paid = (data['paid'] as num?)?.toDouble() ?? (isSale ? total : 0);
  final due = (data['due'] as num?)?.toDouble() ?? total - paid;
  final receiptPaid = numValue(data['receiptPaid']);
  final previousKey = isSale
      ? 'customerPreviousBalance'
      : 'supplierPreviousBalance';
  final previous = data[previousKey] as num?;
  // Saved invoice totals and historical balances remain unchanged.
  // The current account balance is separately read and explicitly labeled.
  final discount = items.fold<double>(0, (sum, item) {
    final base = item['basePrice'] as num?;
    if (!isSale || base == null || numValue(item['discountPercent']) <= 0)
      return sum;
    final difference = base.toDouble() - numValue(item['unitPrice']);
    return sum + (difference > 0 ? difference * numValue(item['quantity']) : 0);
  });
  final gross = total + discount;
  final percent = gross > 0 ? discount / gross * 100 : 0.0;
  final finalBalance = isSale ? null : supplierBalance;
  final finalLabel = finalBalance == null
      ? 'باقي الفاتورة'
      : !isSale && liveSupplierBalance
      ? 'رصيد المورد الحالي'
      : 'الإجمالي المتبقي';
  final totals = <({String label, String value, bool highlight})>[
    (label: 'إجمالي الفاتورة', value: money(gross), highlight: false),
    (
      label: 'نسبة الخصم',
      value: '${percent.toStringAsFixed(2)}%',
      highlight: false,
    ),
    (label: 'قيمة الخصم', value: money(discount), highlight: false),
    (label: 'بعد الخصم', value: money(total), highlight: false),
    (
      label: isSale ? 'الرصيد السابق وقت البيع' : 'الرصيد السابق',
      value: previous == null ? 'غير مسجل' : money(previous),
      highlight: false,
    ),
    (
      label: isSale ? 'الإجمالي المستحق وقت البيع' : 'الإجمالي المستحق',
      value: previous == null ? 'غير مسجل' : money(previous + total),
      highlight: false,
    ),
    (label: 'المدفوع نقدًا', value: money(paid), highlight: false),
    if (isSale && receiptPaid > 0)
      (label: data['onlinePaymentEver'] == true ? 'محصّل بعد الفاتورة' : 'محصّل بسندات قبض',
       value: money(receiptPaid), highlight: false),
    (
      label: isSale && receiptPaid > 0 ? 'باقي هذه الفاتورة الآن' : finalLabel,
      value: money(finalBalance ?? due - receiptPaid),
      highlight: currentCustomerBalance == null,
    ),
    if (currentCustomerBalance != null)
      (label: currentCustomerBalance.label,
       value: currentCustomerBalance.amount == null ? 'غير متاح' : money(currentCustomerBalance.amount!),
       highlight: true),
  ];
  pw.Widget calculationCard(
    ({String label, String value, bool highlight}) entry,
  ) {
    // The diagonal is 45 degrees: equal horizontal and vertical cut distances.
    const shape = '8,0 100,0 108,8 108,44 100,52 8,52 0,44 0,8';
    return pw.Expanded(
      child: pw.Stack(
        children: [
          pw.Positioned.fill(
            child: pw.SvgImage(
              svg:
                  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 52" preserveAspectRatio="none"><polygon points="$shape" fill="${thermal ? '#fffbf0' : entry.highlight ? '#080808' : '#fffbf0'}" stroke="#d4af37" stroke-width="1"/></svg>',
              fit: pw.BoxFit.fill,
            ),
          ),
          pw.Container(
            height: thermal ? 45 : 58,
            padding: pw.EdgeInsets.symmetric(
              horizontal: thermal ? 5 : 8,
              vertical: 7,
            ),
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                centered(
                  entry.label,
                  size: thermal ? 7 : 9,
                  bold: true,
                  color: thermal ? black : entry.highlight ? gold : black,
                ),
                pw.SizedBox(height: 4),
                centered(
                  entry.value,
                  size: thermal ? 11 : 15,
                  bold: true,
                  numeric: entry.value != 'غير مسجل',
                  color: thermal ? black : entry.highlight ? gold : black,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget summary() {
    if (compact80) {
      final entries = isSale
          ? vibCompactThermalSaleSummary(data:data,gross:gross,discount:discount,currentCustomerBalance:currentCustomerBalance)
          : [
              ...totals,
              if (receiptPaid > 0)
                (label:'محصّل بعد الفاتورة',value:money(receiptPaid),highlight:false),
              if (receiptPaid > 0)
                (label:'باقي هذه الفاتورة الآن',value:money(due-receiptPaid),highlight:true),
            ];
      return pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
        for (final entry in entries)
          pw.Container(
            padding:const pw.EdgeInsets.symmetric(vertical:1.5,horizontal:2),
            decoration:pw.BoxDecoration(border:pw.Border(bottom:pw.BorderSide(color:entry.highlight?black:line,width:entry.highlight ? .7 : .25))),
            child:pw.Row(children:[
              pw.Expanded(flex:3,child:txt(entry.label,size:entry.highlight?8:7,bold:entry.highlight)),
              pw.SizedBox(width:3),
              pw.Expanded(flex:2,child:pw.Directionality(
                textDirection:entry.value=='غير مسجل'||entry.value=='غير متاح'?pw.TextDirection.rtl:pw.TextDirection.ltr,
                child:txt(entry.value,size:entry.highlight?8.5:7.5,bold:true,align:pw.TextAlign.left))),
            ]),
          ),
      ]);
    }
    final columns = thermal ? 2 : 4;
    return pw.Column(
      children: [
        if (isSale)
          for (final entry in totals)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 5),
              decoration: pw.BoxDecoration(
                color: entry.highlight ? pale : PdfColors.white,
                border: pw.Border(bottom: pw.BorderSide(color: line, width: .6)),
              ),
              child: pw.Row(children: [
                pw.Expanded(child: txt(entry.label, size: 9, bold: entry.highlight)),
                pw.SizedBox(width: 5),
                pw.Expanded(child: pw.Directionality(
                  textDirection: entry.value == 'غير مسجل' || entry.value == 'غير متاح'
                       ? pw.TextDirection.rtl : pw.TextDirection.ltr,
                  child: txt(entry.value, size: 10, bold: true, align: pw.TextAlign.left))),
              ]),
            )
        else
        for (var offset = 0; offset < totals.length; offset += columns)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Directionality(
              textDirection: pw.TextDirection.ltr,
              child: pw.Row(
                children: [
                  // Explicit reversal keeps the final amount at the physical left edge.
                  for (final entry
                      in totals.sublist(offset, offset + columns).reversed)
                    calculationCard(entry),
                ],
              ),
            ),
          ),
        if (!isSale && receiptPaid > 0)
          pw.Container(
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: line)),
            child: pw.Column(
              children: [
                centered(
                  '${data['onlinePaymentEver'] == true ? 'محصّل بعد الفاتورة' : 'محصّل بسندات قبض'}: ${money(receiptPaid)} ج.م',
                  size: 8,
                ),
                centered(
                  'باقي هذه الفاتورة الآن: ${money(due - receiptPaid)} ج.م',
                  size: 8,
                ),
              ],
            ),
          ),
      ],
    );
  }

  pw.Widget wordmark() => compact80 ? pw.SizedBox(
    height:34,width:126,
    child:pw.Stack(alignment:pw.Alignment.center,children:[
      pw.Positioned.fill(child:pw.SvgImage(
        svg:'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 180 50"><path d="M20 16 Q0 28 20 40 M160 16 Q180 28 160 40" fill="none" stroke="#000" stroke-width="3"/><path d="M70 1 L80 8 L90 0 L100 8 L110 1 L105 14 L75 14 Z" fill="#000"/></svg>')),
      pw.Padding(padding:const pw.EdgeInsets.only(top:9),child:centered('VIB',size:23,bold:true,color:black,numeric:true)),
    ])) : pw.SizedBox(
    height: thermal ? 45 : 60,
    width: compact80 ? 91 : thermal ? 110 : 150,
    child: pw.Stack(
      alignment: pw.Alignment.center,
      children: [
        pw.Positioned.fill(
          child: pw.SvgImage(
            svg:
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 150 60"><path d="M30 14 C-8 18 -8 54 35 56 C6 42 9 29 30 14 M120 14 C158 18 158 54 115 56 C144 42 141 29 120 14" fill="#b58727"/><path d="M57 2 L65 10 L75 0 L85 10 L93 2 L89 16 L61 16 Z" fill="#f8df83"/></svg>',
          ),
        ),
        pw.Padding(
          padding: pw.EdgeInsets.only(top: compact80 ? 8 : 12, left: 3),
          child: centered(
            'VIB',
            size: compact80 ? 24 : thermal ? 34 : 45,
            bold: true,
            color: const PdfColor.fromInt(0xFF815715),
            numeric: true,
          ),
        ),
        pw.Padding(
          padding: pw.EdgeInsets.only(top: compact80 ? 5 : 8),
          child: centered(
            'VIB',
            size: compact80 ? 24 : thermal ? 34 : 45,
            bold: true,
            color: thermal ? black : gold,
            numeric: true,
          ),
        ),
      ],
    ),
  );
  pw.Widget brand() => pw.Column(
    children: [
      wordmark(),
      centered(company, size: compact80 ? 8 : thermal ? 10 : 14, bold: true, color: compact80 ? black : gold),
      centered(
        'ALAA ELGNDY',
        size: compact80 ? 6.7 : thermal ? 8 : 10,
        bold: true,
        color: thermal ? black : gold,
        numeric: true,
      ),
    ],
  );
  pw.Widget legal() => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      if (taxNumber.isNotEmpty) ...[
        centered(
          'البطاقة الضريبية:',
          size: thermal ? 7 : 8,
          color: thermal ? black : PdfColors.white,
        ),
        centered(
          taxNumber,
          size: thermal ? 8 : 9,
          color: thermal ? black : PdfColors.white,
          numeric: true,
        ),
      ],
      if (commercialRegister.isNotEmpty) ...[
        pw.SizedBox(height: 5),
        centered(
          'السجل التجاري:',
          size: thermal ? 7 : 8,
          color: thermal ? black : PdfColors.white,
        ),
        centered(
          commercialRegister,
          size: thermal ? 8 : 9,
          color: thermal ? black : PdfColors.white,
          numeric: true,
        ),
      ],
    ],
  );
  pw.Widget contacts() => pw.Column(
    children: [
      for (final phone in phones)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: centered(
            phone,
            size: thermal ? 8 : 9,
            color: thermal ? black : PdfColors.white,
            numeric: true,
          ),
        ),
    ],
  );
  pw.Widget masthead() => pw.Container(
    padding: pw.EdgeInsets.all(compact80 ? 2 : thermal ? 7 : 12),
    decoration: pw.BoxDecoration(
      color: thermal ? PdfColors.white : black,
      border: pw.Border(bottom: pw.BorderSide(color: thermal ? black : gold, width: compact80 ? .9 : 3)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        if (thermal) ...[
          brand(),
          pw.SizedBox(height: compact80 ? 2 : 6),
          pw.Directionality(
            textDirection: pw.TextDirection.ltr,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Expanded(child: contacts()),
                pw.SizedBox(width: 4),
                pw.Expanded(child: legal()),
              ],
            ),
          ),
        ] else
          pw.Directionality(
            textDirection: pw.TextDirection.ltr,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Expanded(flex: 2, child: contacts()),
                pw.Expanded(flex: 4, child: brand()),
                pw.Expanded(flex: 2, child: legal()),
              ],
            ),
          ),
        if (address.isNotEmpty) ...[
          pw.SizedBox(height: 6),
          centered(address, size: compact80 ? 7 : thermal ? 8 : 10, color: compact80 ? black : PdfColors.white),
        ],
      ],
    ),
  );
  pw.Widget detail(String label, String value, {bool numeric = false}) =>
      pw.Container(
        padding: pw.EdgeInsets.symmetric(vertical:compact80?1.0:6,horizontal:compact80?2.0:6),
        decoration: pw.BoxDecoration(
          color: compact80 ? PdfColors.white : pale,
          border: compact80 ? null : pw.Border.all(color: line, width: .5),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(child: txt(label, size: thermal ? 8 : 9, bold: true)),
            pw.SizedBox(width: 5),
            pw.Flexible(
              flex: 2,
              child: numeric
                  ? pw.Directionality(
                      textDirection: pw.TextDirection.ltr,
                      child: txt(value, size: thermal ? 8 : 9),
                    )
                  : txt(value, size: thermal ? 8 : 9),
            ),
          ],
        ),
      );
  bool hasSavedDiscount(Map<String, dynamic> item) =>
      isSale &&
      item['basePrice'] is num &&
      numValue(item['discountPercent']) > 0;
  double displayUnit(Map<String, dynamic> item) => hasSavedDiscount(item)
      ? numValue(item['basePrice'])
      : numValue(item[isSale ? 'unitPrice' : 'unitCost']);
  double displayLineTotal(Map<String, dynamic> item) => hasSavedDiscount(item)
      ? displayUnit(item) * numValue(item['quantity'])
      : (item['lineTotal'] as num?)?.toDouble() ??
            displayUnit(item) * numValue(item['quantity']);
  // The approved digital invoice has a black page, gold rules and bold
  // white line items. The historic monochrome thermal layout stays unchanged.
  if (!thermal) {
    return _vibGoldDigitalInvoice(
      font:font,boldFont:boldFont??font,logo:logo,isSale:isSale,number:number,
      data:data,items:items,company:company,address:address,taxNumber:taxNumber,
      commercialRegister:commercialRegister,phones:phones,footer:footer,
      partyName:partyName,partyPhone:partyPhone,reference:reference,title:title,
      gross:gross,discount:discount,percent:percent,total:total,paid:paid,due:due,
      receiptPaid:receiptPaid,previous:previous,finalBalance:finalBalance,
      liveSupplierBalance:liveSupplierBalance,currentCustomerBalance:currentCustomerBalance,
      displayUnit:displayUnit,displayLineTotal:displayLineTotal,
    );
  }
  final table = pw.Table(
    columnWidths: {
      0: pw.FlexColumnWidth(narrow ? 1.6 : 1.7),
      1: pw.FlexColumnWidth(narrow ? 1.35 : 1.7),
      2: pw.FlexColumnWidth(narrow ? .8 : 1.0),
      3: pw.FlexColumnWidth(narrow ? 4.5 : 4.25),
      4: pw.FlexColumnWidth(narrow ? .9 : .75),
    },
    border: pw.TableBorder.all(color: compact80 ? black : line, width: compact80 ? .22 : .5),
    children: [
      pw.TableRow(
        repeat: true,
        decoration: pw.BoxDecoration(color: thermal ? PdfColors.white : black),
        children: ['الإجمالي', 'السعر', 'العدد', 'الصنف', 'م']
            .map(
              (v) => pw.Padding(
                padding: pw.EdgeInsets.symmetric(
                  horizontal: thermal ? 1 : 4,
                  vertical: narrow ? 7 : 1.0,
                ),
                child: centered(
                  v,
                  size: compact80 ? 6.1 : thermal ? 7 : 10,
                  bold: true,
                  color: thermal ? black : gold,
                ),
              ),
            )
            .toList(),
      ),
      for (var i = 0; i < items.length; i++)
        pw.TableRow(
          decoration: pw.BoxDecoration(
            color: i.isEven ? pale : PdfColors.white,
          ),
          children:
              vibThermalInvoiceItemCells(
                    zeroBasedIndex: i,
                    total: money(displayLineTotal(items[i])),
                    price: money(displayUnit(items[i])),
                    quantity: '${items[i]['quantity'] ?? 0}',
                    name: '${items[i]['productName'] ?? ''}${numValue(items[i]['discountPercent']) > 0 ? '\nخصم ${items[i]['discountPercent']}%' : ''}',
                  )
                  .asMap()
                  .entries
                  .map(
                    (entry) => pw.Padding(
                      padding: pw.EdgeInsets.symmetric(
                        horizontal: narrow ? 2 : .8,
                        vertical: narrow ? 5 : 1.0,
                      ),
                      child: entry.key == 3
                          ? txt(entry.value, size: narrow ? 8 : 6.4, bold: true)
                          : centered(
                              entry.value,
                              // Fit long monetary amounts while keeping decimal digits together.
                              size: compact80 && entry.key < 2 && entry.value.length > 7
                                  ? (44.8 / entry.value.length).clamp(4.5, 6.4).toDouble()
                                  : compact80 && entry.key == 4 && entry.value.length > 2 ? 5.8 : compact80 ? 6.4 : thermal ? 7 : 9,
                              numeric: true,
                            ),
                    ),
                  )
                  .toList(),
        ),
    ],
  );
  final content = <pw.Widget>[
    masthead(),
    pw.SizedBox(height: compact80 ? 2 : 9),
    pw.Center(
      child: pw.Container(
        padding: pw.EdgeInsets.symmetric(horizontal: compact80?8:22, vertical: compact80?1:6),
        decoration: pw.BoxDecoration(
          color: thermal ? PdfColors.white : black,
          border: compact80 ? null : pw.Border.all(color: thermal ? black : gold),
          borderRadius: pw.BorderRadius.circular(5),
        ),
        child: centered(
          title,
          size: compact80 ? 10 : thermal ? 14 : 19,
          bold: true,
          color: thermal ? black : gold,
        ),
      ),
    ),
    pw.SizedBox(height: compact80 ? 2 : 9),
    detail('رقم الفاتورة', number, numeric: true),
    detail('التاريخ', formatDate(data['createdAt']), numeric: true),
    detail(
      'نوع الفاتورة',
      data['status'] == 'cancelled'
          ? 'ملغاة'
          : data['status'] == 'returned'
          ? 'مرتجعة'
          : due > 0
          ? 'آجل'
          : 'نقدي',
    ),
    detail(
      isSale ? 'اسم العميل' : 'اسم المورد',
      partyName.isEmpty && isSale ? 'بيع نقدي' : partyName,
    ),
    if (partyPhone.isNotEmpty) detail('رقم الهاتف', partyPhone, numeric: true),
    if (!isSale && reference.isNotEmpty)
      detail('رقم فاتورة المورد', reference, numeric: true),
    pw.SizedBox(height: compact80 ? 2 : 9),
    table,
    pw.SizedBox(height: compact80 ? 2 : 9),
    summary(),
  ];
  final charsPerItemLine = narrow ? 15 : 22;
  final estimatedItemLines = items.fold<int>(0, (count, item) {
    final name = '${item['productName'] ?? ''}';
    final wrappedLines = name.isEmpty ? 1 : (name.length + charsPerItemLine - 1) ~/ charsPerItemLine;
    return count + wrappedLines + (numValue(item['discountPercent']) > 0 ? 1 : 0);
  });
  if (thermal && estimatedItemLines > 300) {
    throw StateError('الفاتورة أطول من الحد الآمن للطباعة الحرارية.');
  }
  // Reserve enough length for the complete header, item table, four-row summary, and footer.
  // Add one rendered row-height for each wrapped item-name line so thermal printers
  // do not clip the table or totals at the end of the finite PDF page.
  final thermalPageHeightMm = 205.0 + estimatedItemLines * 8.0
      + (currentCustomerBalance != null ? 20.0 : 0.0);
  if (thermal) {
    pdf.addPage(
      pw.Page(
        // 80mm continuous roll formats its page to the actual content height,
        // instead of a large estimated rectangle with empty trailing paper.
        // This keeps Bluetooth raster and printer-driver/PDF output consistent.
        pageFormat: compact80 ? PdfPageFormat.roll80 : PdfPageFormat(
          (narrow ? 58 : 80) * PdfPageFormat.mm,
          thermalPageHeightMm * PdfPageFormat.mm,
        ),
        margin: const pw.EdgeInsets.all(4 * PdfPageFormat.mm),
        theme: pw.ThemeData.withFont(base: font, bold: compact80 ? (boldFont ?? font) : font),
        textDirection: pw.TextDirection.rtl,
        build: (_) => pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            ...content,
            pw.SizedBox(height: compact80?3:8),
            pw.Divider(color: compact80?black:gold),
            centered(footer, size: compact80?7:8),
          ],
        ),
      ),
    );
  } else {
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(12 * PdfPageFormat.mm),
        maxPages: 100,
        theme: pw.ThemeData.withFont(base: font, bold: font),
        textDirection: pw.TextDirection.rtl,
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox()
            : pw.Column(
                children: [
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      txt(company, bold: true),
                      txt('$title — $number'),
                    ],
                  ),
                  pw.Divider(color: gold),
                ],
              ),
        footer: (context) => pw.Column(
          children: [
            pw.Container(height: 2, color: gold),
            pw.SizedBox(height: 5),
            centered(footer, size: 8),
            pw.SizedBox(height: 3),
            centered(
              'صفحة ${context.pageNumber} / ${context.pagesCount}',
              size: 7,
            ),
          ],
        ),
        build: (_) => content,
      ),
    );
  }
  return pdf.save();
}


// Digital PDF (A4): original invoice amounts stay unchanged, with the
// separately verified current customer balance at the end.
Future<Uint8List> _vibGoldDigitalInvoice({
  required pw.Font font,required pw.Font boldFont,required pw.ImageProvider logo,
  required bool isSale,required String number,required Map<String,dynamic> data,
  required List<Map<String,dynamic>> items,required String company,
  required String address,required String taxNumber,required String commercialRegister,
  required List<String> phones,required String footer,required String partyName,
  required String partyPhone,required String reference,required String title,
  required double gross,required double discount,required double percent,
  required double total,required double paid,required double due,required double receiptPaid,
  required num? previous,required num? finalBalance,required bool liveSupplierBalance,
  required ({String label,num? amount})? currentCustomerBalance,
  required double Function(Map<String,dynamic>) displayUnit,
  required double Function(Map<String,dynamic>) displayLineTotal,
}) async {
  const black=PdfColor.fromInt(0xFF080808), panel=PdfColor.fromInt(0xFF151515),
    alternate=PdfColor.fromInt(0xFF1E1E1E), goldInk=PdfColor.fromInt(0xFFFFD655),
    border=PdfColor.fromInt(0xFF76602C), white=PdfColors.white;
  final pdf=pw.Document();
  String money(num value)=>NumberFormat('#,##0.00','en_US').format(value);
  pw.Widget text(String value,{double size=12,PdfColor color=white,
    pw.TextAlign align=pw.TextAlign.right,bool numeric=false}) => pw.Directionality(
      textDirection:numeric?pw.TextDirection.ltr:pw.TextDirection.rtl,
      child:pw.Text(value,textAlign:align,style:pw.TextStyle(
        color:color,fontSize:size,fontWeight:pw.FontWeight.bold)),
    );
  pw.Widget divider()=>pw.Container(height:1.2,color:goldInk);
  pw.Widget box(pw.Widget child,{double padding=11})=>pw.Container(
    padding:pw.EdgeInsets.all(padding),
    decoration:pw.BoxDecoration(color:panel,border:pw.Border.all(color:border,width:.8),
      borderRadius:pw.BorderRadius.circular(8)),child:child);
  pw.Widget info(String label,String value,{bool numeric=false})=>pw.Column(
    crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      text(label,color:goldInk,size:10),pw.SizedBox(height:3),
      text(value,size:14,numeric:numeric),
    ]);
  pw.Widget summaryRow(String label,String value,{bool highlight=false})=>pw.Container(
    padding:pw.EdgeInsets.symmetric(horizontal:11,vertical:highlight?9:6),
    decoration:pw.BoxDecoration(color:highlight?goldInk:panel,
      border:pw.Border(bottom:pw.BorderSide(color:border,width:.45))),
    child:pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(children:[
      pw.Expanded(child:text(value,numeric:value!='غير متاح',align:pw.TextAlign.left,
        size:highlight?21:14,color:highlight?black:goldInk)),
      pw.SizedBox(width:8),
      pw.Expanded(flex:2,child:text(label,size:highlight?16:12,color:highlight?black:white)),
    ])));
  pw.Widget cell(String value,{bool heading=false,bool name=false,bool totalCell=false})=>
    pw.Padding(padding:pw.EdgeInsets.symmetric(horizontal:name?7:3,vertical:heading?10:12),
      child:text(value,size:heading?10.5:name?11:10.5,
        color:heading?black:totalCell?goldInk:white,
        numeric:!name&&!heading,align:name?pw.TextAlign.right:pw.TextAlign.center));
  String sellingPrice(Map<String,dynamic> item) {
    // Only the selling price actually stored with this purchase is shown.
    // Legacy rows may not have one; a dash is not an invented price.
    final value=item['sellingPrice'];
    final parsed=value is num?value: num.tryParse('$value');
    return parsed==null?'—':money(parsed);
  }
  final headers=isSale
      ?['الإجمالي','سعر الوحدة','الكمية','اسم الصنف','م']
      :['الإجمالي','سعر البيع','سعر الشراء','الكمية','اسم الصنف','م'];
  final weights=isSale?<double>[1.25,1.20,.65,2.4,.4]:<double>[1.12,.92,.96,.62,2.22,.38];
  final itemTable=pw.Table(
    columnWidths:{for(var i=0;i<weights.length;i++)i:pw.FlexColumnWidth(weights[i])},
    border:pw.TableBorder.all(color:border,width:.45),
    children:[
      pw.TableRow(repeat:true,decoration:const pw.BoxDecoration(color:goldInk),
        children:[for(final h in headers)cell(h,heading:true)]),
      for(var i=0;i<items.length;i++)
        pw.TableRow(decoration:pw.BoxDecoration(color:i.isEven?panel:alternate),children:[
          cell(money(displayLineTotal(items[i])),totalCell:true),
          if(!isSale)cell(sellingPrice(items[i])),
          cell(money(displayUnit(items[i]))),
          cell('${items[i]['quantity']??0}'),
          cell('${items[i]['productName']??''}${(items[i]['discountPercent'] as num? ?? 0)>0?'\nخصم ${items[i]['discountPercent']}%':''}',name:true),
          cell('${i+1}'),
        ]),
    ]);
  final defaultBrand=company=='VIB للتجارة والتوزيع';
  final status=data['status']=='cancelled'?'ملغاة':data['status']=='returned'?'مرتجعة':
    due>0?(paid>0?'جزء نقدي والباقي آجل':'آجل'):'نقدي';
  final content=<pw.Widget>[
    pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(
      crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
        pw.Container(width:78,height:78,child:pw.Image(logo,fit:pw.BoxFit.contain)),
        pw.SizedBox(width:14),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
          text(defaultBrand?'علاء الجندي':company,size:24,color:goldInk),
          if(defaultBrand)text('للتجارة والتوزيع',size:14),
          if(address.isNotEmpty)text(address,size:10),
          if(phones.isNotEmpty)text(phones.join('  /  '),size:10,numeric:true),
          if(taxNumber.isNotEmpty)text('البطاقة الضريبية: $taxNumber',size:9,color:goldInk),
          if(commercialRegister.isNotEmpty)text('السجل التجاري: $commercialRegister',size:9,color:goldInk),
        ])),
      ])),
    pw.SizedBox(height:12),divider(),pw.SizedBox(height:13),
    pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(
      crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
          text('رقم الفاتورة',color:goldInk,size:10,align:pw.TextAlign.left),
          text(number,size:20,numeric:true,align:pw.TextAlign.left),
        ])),
        pw.Expanded(flex:2,child:text(title,size:24,color:goldInk)),
      ])),
    pw.SizedBox(height:14),
    box(pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      pw.Directionality(textDirection:pw.TextDirection.ltr,child:pw.Row(children:[
        pw.Expanded(child:info('التاريخ',formatDate(data['createdAt']),numeric:true)),
        pw.SizedBox(width:14),
        pw.Expanded(child:info(isSale?'العميل':'المورد',
          partyName.isEmpty&&isSale?'بيع نقدي':partyName)),
      ])),
      if(partyPhone.isNotEmpty) ...[pw.SizedBox(height:6),text('رقم الهاتف: $partyPhone',size:10)],
      if(!isSale&&reference.isNotEmpty) ...[pw.SizedBox(height:4),text('رقم فاتورة المورد: $reference',size:10)],
    ])),
    pw.SizedBox(height:18),
    itemTable,
    pw.SizedBox(height:8),
    text('العملة: جنيه مصري',color:goldInk,size:10),
    pw.SizedBox(height:8),
    // Keep individual rows breakable on long invoices and never show a
    // customer's historic account balance in place of THIS invoice's due.
    summaryRow('إجمالي الأصناف',money(gross)),
    if(discount>0)summaryRow('نسبة الخصم','${percent.toStringAsFixed(2)}%'),
    summaryRow('الخصم',money(discount)),
    summaryRow('صافي الفاتورة',money(total)),
    summaryRow('المدفوع',money(paid)),
    if(receiptPaid>0)summaryRow(data['onlinePaymentEver']==true?'محصل بعد الفاتورة':'محصل بسندات قبض',money(receiptPaid)),
    summaryRow(receiptPaid>0?'باقي هذه الفاتورة الآن':'المتبقي من الفاتورة',
      money(due-receiptPaid),highlight:currentCustomerBalance==null),
    if(previous!=null) ...[
      pw.SizedBox(height:5),
      summaryRow(isSale?'الرصيد السابق وقت البيع':'الرصيد السابق',money(previous)),
      summaryRow(isSale?'الإجمالي المستحق وقت البيع':'الإجمالي المستحق',money(previous+total)),
    ],
    if(finalBalance!=null)
      summaryRow(liveSupplierBalance?'رصيد المورد الحالي':'رصيد المورد بعد الفاتورة',money(finalBalance)),
    if(currentCustomerBalance!=null)
      summaryRow(currentCustomerBalance.label,
        currentCustomerBalance.amount==null?'غير متاح':money(currentCustomerBalance.amount!),
        highlight:true),
    pw.SizedBox(height:10),
    text('طريقة السداد: $status',size:10),
  ];
  pdf.addPage(pw.MultiPage(
    pageTheme:pw.PageTheme(pageFormat:PdfPageFormat.a4,
      margin:const pw.EdgeInsets.fromLTRB(30,30,30,33),
      textDirection:pw.TextDirection.rtl,
      theme:pw.ThemeData.withFont(base:font,bold:boldFont),
      buildBackground:(_)=>pw.FullPage(ignoreMargins:true,child:pw.Container(
        color:black,padding:const pw.EdgeInsets.all(14),
        child:pw.Container(decoration:pw.BoxDecoration(
          border:pw.Border.all(color:border,width:1)))))),
    maxPages:100,
    header:(context)=>context.pageNumber==1?pw.SizedBox():pw.Column(children:[
      text('$title - $number',size:14,color:goldInk),pw.SizedBox(height:5),divider(),
      pw.SizedBox(height:7),
    ]),
    footer:(context)=>pw.Column(children:[
      divider(),pw.SizedBox(height:6),
      text(footer,size:10,color:goldInk,align:pw.TextAlign.center),
      pw.SizedBox(height:3),
      text('صفحة ${context.pageNumber} / ${context.pagesCount}',size:8,align:pw.TextAlign.center),
    ]),
    build:(_)=>content,
  ));
  return pdf.save();
}
