part of 'main.dart';

// Printable invoice source-of-truth for a single product. Unlike stock
// movements, all rows below are taken from saved invoice line items.
Future<Uint8List> createVibProductInvoiceReportPdf({
  required String productName,
  required String type,
  required List<VibProductInvoiceHit> hits,
  required pw.Font font,
  DateTime? from,
  DateTime? to,
  bool allDates = true,
}) async {
  if (type != 'sales' && type != 'purchases') {
    throw ArgumentError('Unsupported invoice report type');
  }
  final sales = type == 'sales';
  final rows = hits.where((h) => h.type == type).toList()
    ..sort((a, b) => (a.date?.millisecondsSinceEpoch ?? 0)
        .compareTo(b.date?.millisecondsSinceEpoch ?? 0));
  final quantity = rows.fold<double>(0, (sum, row) => sum + row.quantity);
  final total = rows.fold<double>(0, (sum, row) => sum + row.total);
  final invoiceCount = rows.map((row) => row.id).toSet().length;
  final pdf = pw.Document();
  final layout=await _VibGoldReportLayout.load(font);
  final title=sales?'تقرير مبيعات صنف':'تقرير مشتريات صنف';
  final period=allDates?'من أول الفواتير المسجلة':
    'من ${DateFormat('dd/MM/yyyy').format(from!)} إلى ${DateFormat('dd/MM/yyyy').format(to!)}';
  pdf.addPage(pw.MultiPage(pageTheme:layout.pageTheme,maxPages:1000,
    header:(_)=>layout.heading(title,subtitle:'الصنف: '+productName,period:period),
    footer:layout.footer,build:(_)=>[
      layout.summary('عدد الفواتير',invoiceCount.toString()),
      layout.summary('إجمالي الكمية',quantity.toStringAsFixed(0)),
      layout.summary('إجمالي القيمة',total.toStringAsFixed(2),highlight:true),
      pw.SizedBox(height:12),
      if(rows.isEmpty)layout.text('لا توجد فواتير لهذا الصنف في الفترة المختارة')
      else layout.table(['الإجمالي','سعر الوحدة','الكمية','رقم الفاتورة',sales?'العميل':'المورد','التاريخ','م'],
        [1.45,1.05,1,1.05,2,1.2,.35],[
          for(var i=0;i<rows.length;i++)[
            rows[i].total.toStringAsFixed(2),rows[i].price.toStringAsFixed(2),
            rows[i].quantity.toStringAsFixed(0),rows[i].number,
            rows[i].party.isEmpty?'غير مسجل':rows[i].party,
            rows[i].date==null?'غير مسجل':DateFormat('dd/MM/yyyy').format(rows[i].date!),
            '${i+1}',
          ],
        ],numeric:{0,1,2,3,5,6},amounts:{0}),
      pw.SizedBox(height:10),
      layout.text('القيم كما سُجلت في الفواتير الأصلية؛ لا تشمل خصم المرتجعات أو الفواتير الملغاة من الإجمالي.',
        size:9,color:_VibGoldReportLayout.goldInk),
    ]));
  return pdf.save();
}
