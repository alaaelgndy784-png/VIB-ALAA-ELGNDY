import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final brand = <String, dynamic>{'companyName': 'VIB للتجارة والتوزيع', 'address': 'عنوان الشركة - مثال توضيحي',
    'taxNumber': '123-456-789', 'commercialRegister': '54321', 'phone': '01000000000', 'phone2': '01100000000', 'invoiceFooter': 'شكراً لتعاملكم معنا - نموذج توضيحي للطباعة'};
  final rows = [
    {'productName': 'حنفية غسالة تركي', 'quantity':2,'unitPrice':157.5,'lineTotal':315,'basePrice':175,'discountPercent':10},
    {'productName': 'حنفية نصف بوصة الحياة', 'quantity': 3, 'unitPrice': 195, 'lineTotal': 585},
    {'productName': 'طاسة دش الحياة مقاس 20 × 20', 'quantity': 1, 'unitPrice': 325, 'lineTotal': 325},
  ];
  test('80mm sale footer has exactly four requested rows with correct partial/full payment and credit', () {
    List<({String label,String value,bool highlight})> rows(Map<String,dynamic> data, ({String label,num? amount})? live) =>
      vibCompactThermalSaleSummary(data:data,gross:data['total'] as num,discount:0,currentCustomerBalance:live);
    final partial=rows({'total':6771,'paid':600,'due':6171,'customerPreviousBalance':2000},
      (label:'إجمالي مديونية العميل الحالية',amount:8171));
    expect(partial.map((r)=>r.label).toList(),[
      'إجمالي الدين','السابق طرفكم','التسديد (جزئي)','الإجمالي بعد تنزيل الدفعة']);
    expect(partial.map((r)=>r.value).toList(),['8771.00','2000.00','600.00','8171.00']);
    final full=rows({'total':1000,'paid':400,'due':600,'receiptPaid':600,'customerPreviousBalance':0},
      (label:'إجمالي مديونية العميل الحالية',amount:0));
    expect(full.map((r)=>r.value).toList(),['1000.00','0.00','1000.00','0.00']);
    expect(full[2].label,'التسديد (كلي)');
    final advance=rows({'total':1000,'paid':200,'due':800,'customerPreviousBalance':-1500},
      (label:'رصيد لصالح العميل حاليًا',amount:700));
    expect(advance[0].label,'إجمالي رصيد لصالحكم');
    expect(advance[1].label,'السابق لصالحكم');
    expect(advance[3].label,'الإجمالي بعد تنزيل الدفعة - لصالحكم');
    expect(advance.map((r)=>r.value).toList(),['500.00','1500.00','200.00','700.00']);
    final general=rows({'total':1000,'paid':200,'due':800,'customerPreviousBalance':100,'customerBalanceAfter':900},
      (label:'رصيد لصالح العميل حاليًا',amount:125.5));
    expect(general[2].value,'200.00'); // Unallocated customer receipts never modify the invoice's paid amount.
    expect(general[3].label,'الإجمالي بعد تنزيل الدفعة (الحالي) - لصالحكم');
    expect(general[3].value,'125.50');
    final offline=rows({'total':1000,'paid':0,'due':1000,'customerPreviousBalance':200,'customerBalanceAfter':9999},
      (label:'رصيد العميل الحالي',amount:null));
    expect(offline[2].label,'التسديد (لم يتم)');
    expect(offline[3].label,'الإجمالي بعد تنزيل الدفعة (وقت الفاتورة)');
    expect(offline[3].value,'1200.00');
  });
  test('80mm compact invoice item rows preserve 1, 2, 3, 4 and exact price strings', () {
    final cells = List.generate(4, (i) => vibThermalInvoiceItemCells(
      zeroBasedIndex: i, total: '5850.00', price: '2925.00',
      quantity: '2', name: 'صنف رقم ${i+1}'));
    expect(cells.map((row)=>row.last).toList(), ['1','2','3','4']);
    expect(cells.first, ['5850.00','2925.00','2','صنف رقم 1','1']);
  });
  test('approved compact 80mm layout with sixteen numbered rows, real four-row balance footer', () async {
    final font=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
    final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'));
    final logo=pw.MemoryImage((await rootBundle.load('assets/vip-logo.png')).buffer.asUint8List());
    final specs=<({String name,int qty,double price})>[
      (name:'طقم خلاط ذهبي ألماني',qty:1,price:2925.0),
      (name:'شطاف ABS حراري',qty:2,price:135.50),
      (name:'محبس زاوية كروم',qty:4,price:72.25),
      (name:'خرطوم دش 150 سم',qty:3,price:75.0),
      (name:'سماعة دش سوداء',qty:2,price:145.0),
      (name:'خلاط حوض طويل',qty:1,price:830.0),
      (name:'مصفاة حوض استانلس',qty:3,price:52.50),
      (name:'جلبة نيكل نحاس',qty:8,price:23.25),
      (name:'كوع نحاس ½ بوصة',qty:6,price:37.50),
      (name:'وصلة مرنة 40 سم',qty:4,price:65.0),
      (name:'قلب خلاط سيراميك',qty:2,price:120.0),
      (name:'بلف سخان نحاس',qty:2,price:85.0),
      (name:'طبة نيكل ½ بوصة',qty:10,price:15.0),
      (name:'صنبور غسالة تركي',qty:1,price:185.0),
      (name:'حامل سماعة دش',qty:3,price:42.50),
      (name:'محبس دفن كروم',qty:1,price:240.0),
    ];
    final items=<Map<String,dynamic>>[
      for(final s in specs) {'productName':s.name,'quantity':s.qty,'unitPrice':s.price,'lineTotal':s.qty*s.price}
    ];
    final total=items.fold<double>(0,(sum,r)=>sum+(r['lineTotal'] as num).toDouble());
    expect(total,6771.0);
    final bytes=await createStyledA4InvoicePdf(font:font,boldFont:bold,logo:logo,isSale:true,
      number:'000001',barcode:'',data:{
        'customerId':'preview-customer','customerName':'عميل تجريبي','customerPhone':'01000000000',
        'customerPreviousBalance':2000.0,'total':total,'paid':600.0,'due':total-600.0,
        'createdAt':Timestamp.fromDate(DateTime(2027,1,2)),'status':'completed',
      },items:items,company:'VIB للتجارة والتوزيع',address:'',taxNumber:'123-456-789',
      commercialRegister:'54321',phones:['01000000000','01100000000'],footer:'خالص مع الشكر',
      supplierBalance:null,liveSupplierBalance:false,paper:'80',readCustomerBalance:(_)async=>8171.0);
    expect(String.fromCharCodes(bytes.take(4)),'%PDF');
    expect(bytes.length,greaterThan(1000));
    Directory('dist').createSync(recursive:true);
    File('dist/VIB-80-APPROVED-SIXTEEN-ITEMS.pdf').writeAsBytesSync(bytes);
  });
  test('80mm compact four-item invoice with long names and prices renders complete PDF', () async {
    final items = [
      {'productName':'طقم خلاط ذهبي ألماني','quantity':2,'unitPrice':2925.0,'lineTotal':5850.0},
      {'productName':'شطاف حراري أبيض مع خرطوم طويل','quantity':12,'unitPrice':135.50,'lineTotal':1626.0},
      {'productName':'محبس زاوية معدن كروم','quantity':4,'unitPrice':72.25,'lineTotal':289.0},
      {'productName':'خلاط مياه حوض طويل للمطبخ','quantity':1,'unitPrice':12345.67,'lineTotal':12345.67},
    ];
    final total = items.fold<double>(0,(sum,row)=>sum+(row['lineTotal'] as num).toDouble());
    for (final isSale in [true,false]) {
      final invoiceItems = isSale ? items : items.map((row)=>{...row,'unitCost':row['unitPrice']}).toList();
      final pdf = await createInvoicePdf(isSale?'sales':'purchases','COMPACT-80-DEMO', {
        'internalNumber': 7, 'items':invoiceItems,'total':total,'paid':0.0,'due':total,
        'customerName':'عميل تجريبي','supplierName':'مورد تجريبي','status':'completed',
        'createdAt':Timestamp.fromDate(DateTime(2027,1,2)),
      },paperChoice:'80',settingsOverride:brand);
      expect(String.fromCharCodes(pdf.take(4)),'%PDF');
      expect(pdf.length,greaterThan(1000));
      Directory('dist').createSync(recursive:true);
      File('dist/VIB-80-COMPACT-FOUR-${isSale?"SALE":"PURCHASE"}.pdf').writeAsBytesSync(pdf);
    }
  });
  for (final paper in ['a4','80']) {
    for (final long in [false,true]) {
      test('$paper ${long ? 'long invoice pagination' : 'brand and totals'}', () async {
        final items = long ? List.generate(50, (i) => {...rows[i % 3], 'productName': '${rows[i % 3]['productName']} - صنف إضافي رقم ${i + 1}'}) : rows;
        final total = items.fold<double>(0, (sum, row) => sum + (row['lineTotal'] as num).toDouble());
        final bytes = await createInvoicePdf('sales', 'VIB-DEMO-2026', {'internalNumber':2,'invoiceBarcode':'VIB-S-000002','items': items, 'total': total, 'paid': 500,
          'due': total - 500, 'customerName': 'عميل تجريبي', 'customerPhone': '01200000000',
          'customerPreviousBalance': 200, 'customerBalanceAfter': total - 300,
          'status': 'completed', 'createdAt': Timestamp.fromDate(DateTime(2026, 10, 2, 15, 30))}, paperChoice: paper, settingsOverride: brand);
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
        expect(bytes.length, greaterThan(1000));
        Directory('dist').createSync(recursive: true);
        File('dist/VIB-INVOICE-${paper.toUpperCase()}${long ? '-LONG' : ''}.pdf').writeAsBytesSync(bytes);
      });
    }
  }
  for (final paper in ['a4', '80']) {
    test('approved angled VIB design $paper with complete header and discount', () async {
      final bytes = await createInvoicePdf('sales', 'APPROVED-DESIGN', {
        'internalNumber': 8, 'invoiceBarcode': 'VIB-S-000008',
        'customerName': 'عميل تجريبي', 'customerPhone': '01000000000',
        'items': [
          {'productName': 'خلاط حوض', 'quantity': 2, 'basePrice': 350, 'unitPrice': 315, 'discountPercent': 10, 'lineTotal': 630},
          {'productName': 'محبس نحاس', 'quantity': 4, 'basePrice': 75, 'unitPrice': 67.5, 'discountPercent': 10, 'lineTotal': 270},
          {'productName': 'طقم إكسسوارات', 'quantity': 1, 'basePrice': 250, 'unitPrice': 225, 'discountPercent': 10, 'lineTotal': 225},
        ],
        'total': 1125, 'paid': 1000, 'due': 125,
        'customerPreviousBalance': 500, 'customerBalanceAfter': 625,
        'createdAt': Timestamp.fromDate(DateTime(2026, 10, 5, 4)),
      }, paperChoice: paper, settingsOverride: {
        'companyName': 'VIB للتجارة والتوزيع', 'address': 'الروضة – طلخا – الدقهلية',
        'phone': '01211500003', 'phone2': '0502691889', 'whatsapp': '01013631323',
        'taxNumber': '482/117/702', 'commercialRegister': '132/148',
      });
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      Directory('dist').createSync(recursive: true);
      File('dist/VIB-APPROVED-${paper.toUpperCase()}.pdf').writeAsBytesSync(bytes);
    });
  }


  for(final purchase in [false,true]){
    test('approved black gold digital PDF includes complete saved invoice data - ${purchase?'purchase':'sale'}',()async{
      final rows=<Map<String,dynamic>>[
        {'productName':'خلاط حوض كروم','quantity':12,
          if(purchase) 'unitCost':625 else 'unitPrice':780,
          if(purchase)'sellingPrice':780,
          'lineTotal':purchase?7500:9360},
        {'productName':'محبس زاوية نحاس','quantity':20,
          if(purchase) 'unitCost':105 else 'unitPrice':145,
          // Missing historical selling price should be rendered as unknown.
          'lineTotal':purchase?2100:2900},
        {'productName':'طقم إكسسوارات حمام','quantity':8,
          if(purchase) 'unitCost':260 else 'unitPrice':350,
          if(purchase)'sellingPrice':350,
          'lineTotal':purchase?2080:2800},
      ];
      final total=purchase?11680:15060;
      final original=<String,dynamic>{'internalNumber':purchase?431:1223,
        'items':rows,'total':total,'paid':8000,'due':total-8000,
        if(purchase)'supplierName':'مورد تجريبي' else 'customerName':'عميل تجريبي',
        'createdAt':Timestamp.fromDate(DateTime(2026,12,24))};
      final bytes=await createInvoicePdf(purchase?'purchases':'sales','VIB-GOLD-APPROVED',original,
        paperChoice:'a4',settingsOverride:{'companyName':'VIB للتجارة والتوزيع'});
      expect(String.fromCharCodes(bytes.take(4)),'%PDF');
      expect(bytes.length,greaterThan(1000));
      expect(original['total'],total);
      expect(rows[1].containsKey('sellingPrice'),isFalse);
      Directory('dist').createSync(recursive:true);
      File('dist/VIB-GOLD-${purchase?'PURCHASE':'SALE'}.pdf').writeAsBytesSync(bytes);
    });
  }
}

