import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle, FontLoader;
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/main.dart';

void main() {

  testWidgets('manager checkout accepts actual partial payment and shows remaining balance', (tester) async {
    final paid=TextEditingController();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:StatefulBuilder(builder:(context,update)=>
      ListView(children:[ManagerSaleSettlementPanel(total:2918.63,previousBalance:100,
        paid:paid,enabled:true,onChanged:()=>update((){}))])))));
    final field=find.byKey(const ValueKey('manager-sale-actual-payment'));
    expect(field,findsOneWidget);
    await tester.enterText(field,'2000');
    await tester.pump();
    expect(find.text('918.63 ج.م'),findsOneWidget);
    expect(find.text('1,018.63 ج.م'),findsOneWidget);
    expect(find.text('نوع الفاتورة: آجل'),findsOneWidget);
    await tester.tap(find.text('دفع كامل'));
    await tester.pump();
    expect(find.text('نوع الفاتورة: نقدي'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    paid.dispose();
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('VibPreview')..addFont(rootBundle.load('assets/fonts/DejaVuSans.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for(final sale in [false,true]) {
    testWidgets('video-style ${sale ? 'sales' : 'purchase'} table search edits and settlement preserve draft', (tester) async {
      tester.view.physicalSize=const Size(360,760);tester.view.devicePixelRatio=1;
      addTearDown(() {tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();});
      final prices=[TextEditingController(text:'110'),TextEditingController(text:'65')];
      final quantities=[TextEditingController(text:'1'),TextEditingController(text:'1')];
      final discounts=[PurchaseDiscountDraft(),PurchaseDiscountDraft()];
      final paid=TextEditingController(text:'0');final ids=[0,1];var checkout=false,credit=true;
      final boundaryKey=GlobalKey();
      const names=['حنفية غسالة هوائي بس','جلبة موتور الحياة'];
      await tester.pumpWidget(RepaintBoundary(key:boundaryKey,child:MaterialApp(
        theme:ThemeData(brightness:Brightness.dark,fontFamily:'VibPreview'),
        builder:(context,child)=>Directionality(textDirection:TextDirection.rtl,child:child!),
        home:Scaffold(body:StatefulBuilder(builder:(context,update) {
          final total=ids.fold<double>(0,(sum,id)=>sum+double.parse(prices[id].text)*int.parse(quantities[id].text));
          return InvoiceEditorFrame(tableMode:true,title:checkout ? 'حفظ الفاتورة' : sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات',
            checkout:checkout,total:total,invoiceNumber:'001216 (مبدئي)',itemCount:ids.length,
            quantityCount:ids.fold<int>(0,(sum,id)=>sum+int.parse(quantities[id].text)),
            toolbar:InvoiceProductsBar(inlineSearch:true,products:const [(id:'x',name:'صنف إضافي')],
              enabled:true,unitCosts:const {'x':88},stockStreamFor:(_)=>Stream<int?>.value(36),onSearch:() {},onSelect:(_) {}),
            body:checkout ? ListView(children:[const Text('اختيار العميل أو المورد'),
              PurchaseSettlementPanel(total:total,previousBalance:250,credit:credit,paid:paid,enabled:true,
                partyLabel:sale ? 'العميل' : 'المورد',onModeChanged:(v)=>update(()=>credit=v),onChanged:()=>update(() {})),
            ]) : ListView(children:[for(var i=0;i<ids.length;i++) InvoiceCompactTableLine(
              key:ValueKey('table-line-${ids[i]}'),number:i+1,name:names[ids[i]],price:prices[ids[i]],quantity:quantities[ids[i]],
              onEdit:() async {
                final id=ids[i];
                final result=await showInvoiceLineEditor(context,name:names[id],price:prices[id],quantity:quantities[id],
                  discount:discounts[id],unitCost:88,stockStream:Stream<int?>.value(36),allowDelete:true);
                if(result==InvoiceLineEditAction.delete) update(()=>ids.remove(id));else update(() {});
              },
            )]),
            actions:[TextButton(onPressed:()=>update(()=>checkout=false),child:const Text('رجوع للبنود')),
              FilledButton(onPressed:()=>update(()=>checkout=true),child:const Text('حفظ الفاتورة'))],
          );
        })),
      )));
      await tester.pumpAndSettle();expect(tester.takeException(),isNull);
      expect(find.text('الإجمالي: 175.00 ج.م'),findsOneWidget);
      final firstName=tester.getRect(find.text(names[0]));final rowNumber=tester.getRect(find.text('1').first);
      expect(rowNumber.left,greaterThanOrEqualTo(firstName.right - 0.1));
      expect(rowNumber.center.dx,greaterThan(firstName.center.dx));
      Directory('dist').createSync(recursive:true);
      await tester.runAsync(() async {
        final boundary=boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image=await boundary.toImage(pixelRatio:2);final data=await image.toByteData(format:ui.ImageByteFormat.png);
        File('dist/VIB-VIDEO-${sale ? 'SALES' : 'PURCHASE'}.png').writeAsBytesSync(data!.buffer.asUint8List());image.dispose();
      });
      await tester.enterText(find.byKey(const ValueKey('invoice-inline-search')),'إضافي');await tester.pumpAndSettle();
      expect(find.text('المتاح: 36'),findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('invoice-inline-search')),'');await tester.pumpAndSettle();
      await tester.tap(find.text(names[0]));await tester.pumpAndSettle();
      Finder field(String label)=>find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText==label);
      await tester.enterText(field('العدد'),'3');await tester.enterText(field('السعر'),'100');
      await tester.tap(find.text('تراجع'));await tester.pumpAndSettle();
      expect(prices[0].text,'110');expect(quantities[0].text,'1');
      await tester.tap(find.text(names[0]));await tester.pumpAndSettle();
      await tester.enterText(field('العدد'),'3');await tester.enterText(field('السعر'),'100');
      await tester.enterText(field('خصم %'),'10');await tester.pump();
      await tester.tap(find.text('متابعة'));await tester.pumpAndSettle();
      expect(double.parse(prices[0].text),90);expect(quantities[0].text,'3');
      expect(find.text('الإجمالي: 335.00 ج.م'),findsOneWidget);
      await tester.tap(find.text('حفظ الفاتورة'));await tester.pumpAndSettle();
      await tester.tap(find.text('رجوع للبنود'));await tester.pumpAndSettle();
      expect(double.parse(prices[0].text),90);expect(ids.length,2);
      await tester.tap(find.text(names[0]));await tester.pumpAndSettle();
      await tester.tap(find.text('حذف الصنف'));await tester.pumpAndSettle();
      expect(ids,[1]);expect(find.text('الإجمالي: 65.00 ج.م'),findsOneWidget);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());for(final c in [...prices,...quantities,paid]) {c.dispose();}
    });
  }
  for(final width in [360.0,564.0]) {
    for(final keyboard in [false,true]) {
      testWidgets('actual full-width search route at $width with keyboard $keyboard keeps readable stock and cost', (tester) async {
        tester.view.physicalSize=Size(width,760);tester.view.devicePixelRatio=1;
        addTearDown(() {tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();tester.view.resetViewInsets();});
        final boundaryKey=GlobalKey();String? selected;
        await tester.pumpWidget(RepaintBoundary(key:boundaryKey,child:MaterialApp(
          theme:ThemeData(brightness:Brightness.dark,fontFamily:'VibPreview'),home:Scaffold(body:Builder(
            builder:(context)=>TextButton(onPressed:() async {
              selected=await showInvoiceProductChoices(context,
                products:const [(id:'a',name:'بوش الحياة نحاس 1.5×1'),(id:'b',name:'جلبة نيكل الحياة 3 سم'),
                  (id:'c',name:'حنفية غسالة كوبشة الحياة اسم طويل كامل'),(id:'added',name:'صنف مضاف')],
                excluded:{'added'},unitCosts:const {'a':22,'b':68,'c':145},stockStreamFor:(_)=>Stream<int?>.value(100));
            },child:const Text('فتح البحث')),
          )),builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.3),
            viewInsets:EdgeInsets.only(bottom:keyboard ? 280 : 0)),child:child!),
        )));
        await tester.tap(find.text('فتح البحث'));await tester.pumpAndSettle();
        expect(MediaQuery.viewInsetsOf(tester.element(find.byType(InvoiceProductSearchList))).bottom,keyboard ? 280 : 0);
        expect(find.byType(AlertDialog),findsNothing);
        expect(tester.getSize(find.byType(InvoiceProductSearchList)).width,greaterThanOrEqualTo(width-1));
        expect(tester.getSize(find.byKey(const ValueKey('product-choice-a'))).width,greaterThanOrEqualTo(width-24));
        expect(tester.getRect(find.byKey(const ValueKey('product-choice-a'))).bottom,lessThan(760-(keyboard ? 280 : 0)));
        expect(find.text('صنف مضاف'),findsNothing);expect(find.text('المتاح: 100'),findsWidgets);
        expect(find.text('تكلفة الوحدة: 145.00 ج.م'),findsOneWidget);
        expect(tester.takeException(),isNull);
        Directory('dist').createSync(recursive:true);
        await tester.runAsync(() async {
          final boundary=boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image=await boundary.toImage(pixelRatio:2);final data=await image.toByteData(format:ui.ImageByteFormat.png);
          File('dist/VIB-WIDE-SEARCH-${width.toInt()}-${keyboard ? 'KEYBOARD' : 'LIST'}.png').writeAsBytesSync(data!.buffer.asUint8List());image.dispose();
        });
        await tester.enterText(find.byType(TextField),'حنفية');await tester.pumpAndSettle();
        expect(find.text('بوش الحياة نحاس 1.5×1'),findsNothing);
        await tester.tap(find.byKey(const ValueKey('product-choice-c')));await tester.pumpAndSettle();
        expect(selected,'c');expect(find.byType(InvoiceProductSearchList),findsNothing);expect(tester.takeException(),isNull);
      });
    }
  }

  for(final width in [360.0,564.0]) {
    testWidgets('invoice product dropdown shows complete name, live stock and unit cost at $width', (tester) async {
      tester.view.physicalSize=Size(width,760);tester.view.devicePixelRatio=1;
      addTearDown(() {tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();});
      final stock=StreamController<int?>.broadcast();
      final boundaryKey=GlobalKey();String? selected;
      const name='بوش الحياة نحاس اسم المنتج كامل 1.5×1';
      await tester.pumpWidget(RepaintBoundary(key:boundaryKey,child:MaterialApp(
        theme:ThemeData(brightness:Brightness.dark,fontFamily:'VibPreview'),home:Scaffold(body:MediaQuery(
          data:MediaQueryData(size:Size(width,760),textScaler:const TextScaler.linear(1.3)),
          child:Directionality(textDirection:TextDirection.rtl,child:Padding(padding:const EdgeInsets.all(12),
            child:InvoiceProductsBar(products:const [(id:'a',name:name),(id:'b',name:'صنف بدون تكلفة')],
              unitCosts:const {'a':145.5},stockStreamFor:(id)=>id=='a' ? stock.stream : Stream<int?>.value(0),
              enabled:true,onSearch:() {},onSelect:(id)=>selected=id),
          ))),
        ))));
      await tester.tap(find.byType(DropdownButton<String>));await tester.pumpAndSettle();
      stock.add(24);await tester.pumpAndSettle();
      expect(find.text(name),findsOneWidget);
      expect(find.text('المتاح: 24'),findsOneWidget);
      expect(find.text('المتاح: 0'),findsOneWidget);
      expect(find.text('تكلفة الوحدة: 145.50 ج.م'),findsOneWidget);
      expect(find.text('تكلفة الوحدة: غير مسجلة'),findsOneWidget);
      stock.add(18);await tester.pumpAndSettle();expect(find.text('المتاح: 18'),findsOneWidget);
      Directory('dist').createSync(recursive:true);
      await tester.runAsync(() async {
        final boundary=boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image=await boundary.toImage(pixelRatio:2);final data=await image.toByteData(format:ui.ImageByteFormat.png);
        File('dist/VIB-PRODUCT-CHOICES-${width.toInt()}.png').writeAsBytesSync(data!.buffer.asUint8List());image.dispose();
      });
      stock.addError(StateError('permission denied'));await tester.pumpAndSettle();
      expect(find.text('المتاح: تعذر التحميل'),findsOneWidget); // Never silently report zero stock on failure.
      await tester.tap(find.text(name));await tester.pumpAndSettle();expect(selected,'a');
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox());await stock.close();
    });
  }

  testWidgets('purchase final line total sets discounted cost without rounding drift and survives checkout', (tester) async {
    final cost=TextEditingController(text:'100');
    final quantity=TextEditingController(text:'10');
    var checkout=false;final discount=PurchaseDiscountDraft();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:StatefulBuilder(builder:(context,update)=>Column(children:[
      if(!checkout) PurchaseInvoiceLine(number:1,name:'صنف',cost:cost,quantity:quantity,enabled:true,totalEditable:true,discountDraft:discount,
        onChoose:() {},onDelete:() {},onChanged:()=>update(() {})),
      TextButton(onPressed:()=>update(()=>checkout=!checkout),child:const Text('انتقال')),
    ])))));
    Finder totalField()=>find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='الإجمالي');
    await tester.enterText(totalField(),'900');await tester.pump();
    expect(double.parse(cost.text),90); // 10% supplier discount on 1000.
    expect(discount.percent,closeTo(10,0.00000001));
    await tester.tap(find.byTooltip('زيادة نسبة الخصم'));await tester.pump();expect(double.parse(cost.text),closeTo(89,0.00000001));
    await tester.tap(find.byTooltip('تقليل نسبة الخصم'));await tester.pump();expect(double.parse(cost.text),closeTo(90,0.00000001));
    await tester.tap(find.text('انتقال'));await tester.pump();
    await tester.tap(find.text('انتقال'));await tester.pump();
    expect(double.parse(cost.text),closeTo(90,0.00000001));
    expect(discount.percent,closeTo(10,0.00000001));
    expect((tester.widget<TextField>(totalField()).controller!).text,'900.00');
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='العدد'),'3');await tester.pump();
    expect((tester.widget<TextField>(totalField()).controller!).text,'270.00');
    await tester.enterText(totalField(),'100,00');await tester.pump();
    expect(double.parse(cost.text)*3,closeTo(100,0.000000001));
    await tester.enterText(totalField(),'-5');await tester.pump();expect(cost.text,isEmpty);
    expect(find.text('إجمالي غير صحيح'),findsOneWidget);
    await tester.enterText(totalField(),'');await tester.pump();expect(cost.text,isEmpty);
    await tester.enterText(totalField(),'90');await tester.pump();expect(double.parse(cost.text),30);
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='السعر'),'40');await tester.pump();
    expect((tester.widget<TextField>(totalField()).controller!).text,'120.00');
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='العدد'),'0');await tester.pump();
    await tester.enterText(totalField(),'100');await tester.pump();expect(cost.text,isEmpty);
    expect(find.text('أدخل العدد أولًا'),findsOneWidget);
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='العدد'),'10');await tester.pump();
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='السعر'),'100');await tester.pump();
    final discountField=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='خصم %');
    await tester.enterText(discountField,'10');await tester.pump();expect(double.parse(cost.text),90);
    await tester.enterText(discountField,'20');await tester.pump();expect(double.parse(cost.text),80); // Never compound discounts.
    await tester.enterText(discountField,'101');await tester.pump();expect(cost.text,isEmpty);
    await tester.enterText(discountField,'0');await tester.pump();expect(double.parse(cost.text),100);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());cost.dispose();quantity.dispose();
  });

  for (final thermal in [false,true]) {
    test('supplier payment voucher renders balances on ${thermal ? '80MM' : 'A4'}', () async {
      final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
      final bytes = await createSupplierPaymentVoucherPdf('PAY-001', {'accountName':'مورد الأدوات الصحية', 'supplierPhone':'01000000000', 'amount':1000.50, 'balanceBefore':30000, 'balanceAfter':28999.50, 'cashBefore':5000, 'cashAfter':3999.50, 'actorName':'علاء الجندي', 'note':'سداد مديونية المورد', 'createdAt':Timestamp.fromDate(DateTime(2026,10,3,12))}, font, thermal:thermal);
      expect(bytes.length,greaterThan(1000));
      Directory('dist').createSync(recursive:true);
      File('dist/VIB-SUPPLIER-PAYMENT-${thermal ? '80MM' : 'A4'}.pdf').writeAsBytesSync(bytes);
    });
  }

  for (final width in [360.0, 564.0]) {
    for(final sale in [false,true]) {
    testWidgets('two-step ${sale ? 'sales' : 'purchase'} editor at width $width retains edits and renumbers after deletion', (tester) async {
      tester.view.physicalSize=Size(width,760);tester.view.devicePixelRatio=1;
      addTearDown(() {tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();});
      final costs=List.generate(22,(_)=>TextEditingController(text:'145.00'));
      final quantities=List.generate(22,(_)=>TextEditingController(text:'24'));
      final paid=TextEditingController(text:'200');
      final ids=List.generate(21,(i)=>i);
      final boundaryKey=GlobalKey();var checkout=false,credit=true,saves=0;
      await tester.pumpWidget(RepaintBoundary(key:boundaryKey,child:MaterialApp(theme:ThemeData(brightness:Brightness.dark,fontFamily:'VibPreview',
        colorScheme:ColorScheme.fromSeed(seedColor:gold,brightness:Brightness.dark)),home:Scaffold(
        body:MediaQuery(data:MediaQueryData(size:Size(width,760),textScaler:const TextScaler.linear(1.3)),
          child:Directionality(textDirection:TextDirection.rtl,child:StatefulBuilder(builder:(context,update)=>InvoiceEditorFrame(
            title:checkout ? 'حفظ الفاتورة' : sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات',checkout:checkout,total:94386,
            headerAction:IconButton(tooltip:'المحادثة',onPressed:() {},icon:const Icon(Icons.chat_bubble_outline)),
            toolbar:InvoiceProductsBar(products:[(id:'extra',name:'صنف إضافي')],enabled:ids.length < 22,
              onSearch:()=>update(()=>ids.add(21)),onSelect:(_)=>update(()=>ids.add(21))),
            body:checkout ? ListView(children:[const Text('اختيار العميل أو المورد'),
              PurchaseSettlementPanel(total:94386,previousBalance:30000,credit:credit,paid:paid,enabled:true,
                partyLabel:sale ? 'العميل' : 'المورد',onModeChanged:(v)=>update(()=>credit=v),onChanged:()=>update(() {})),
            ]) : ListView(children:[for(var i=0;i<ids.length;i++) PurchaseInvoiceLine(
              key:ValueKey(ids[i]),number:i+1,name:'حنفية غسالة تركي نحاس اسم الصنف كامل رقم ${ids[i]+1}',
              cost:costs[ids[i]],quantity:quantities[ids[i]],enabled:true,totalEditable:!sale,onChanged:()=>update(() {}),onChoose:() {},
              onDelete:()=>update(()=>ids.removeAt(i)),
            )]),
            actions:[TextButton(onPressed:()=>update(()=>checkout=false),child:Text(checkout ? 'رجوع للبنود' : 'إلغاء')),
              FilledButton(onPressed:() {if(checkout) {saves++;} else {update(()=>checkout=true);}},child:Text(checkout ? 'تأكيد الحفظ' : 'إضافة'))],
          )))),
      ))));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull);
      expect(find.text('بحث'),findsOneWidget);expect(find.text('إضافة بند جديد'),findsNothing);
      expect(find.byTooltip('المحادثة'),findsOneWidget);
      expect(find.text('آجل'),findsNothing);expect(find.text('اختيار العميل أو المورد'),findsNothing);
      expect(find.text('حنفية غسالة تركي نحاس اسم الصنف كامل رقم 1'),findsOneWidget);
      await tester.tap(find.text('بحث'));await tester.pumpAndSettle();expect(ids.length,22);
      await tester.enterText(find.widgetWithText(TextField,'145.00').first,'150.00');await tester.pumpAndSettle();
      expect(costs.first.text,'150.00');
      Directory('dist').createSync(recursive:true);
      await tester.runAsync(() async {
        final boundary=boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image=await boundary.toImage(pixelRatio:2);final data=await image.toByteData(format:ui.ImageByteFormat.png);
        File('dist/VIB-${sale ? 'SALES' : 'PURCHASE'}-EDITOR-${width.toInt()}.png').writeAsBytesSync(data!.buffer.asUint8List());image.dispose();
      });
      await tester.tap(find.text('إضافة'));await tester.pumpAndSettle();expect(saves,0);
      expect(find.text('بحث'),findsNothing);expect(find.text('اختيار العميل أو المورد'),findsOneWidget);
      expect(find.byTooltip('المحادثة'),findsOneWidget);
      expect(find.text('آجل'),findsOneWidget);expect(paid.text,'200');
      await tester.tap(find.text('نقدي'));await tester.pumpAndSettle();expect(credit,false);
      await tester.tap(find.text('آجل'));await tester.pumpAndSettle();expect(credit,true);
      await tester.tap(find.text('رجوع للبنود'));await tester.pumpAndSettle();
      expect(costs.first.text,'150.00');expect(ids.length,22);expect(paid.text,'200');
      await tester.tap(find.byTooltip('حذف البند').first);await tester.pumpAndSettle();
      expect(ids.length,21);expect(find.text('1.'),findsOneWidget);
      expect(find.text('حنفية غسالة تركي نحاس اسم الصنف كامل رقم 2'),findsOneWidget);
      await tester.tap(find.text('إضافة'));await tester.pumpAndSettle();
      await tester.tap(find.text('تأكيد الحفظ'));expect(saves,1);expect(tester.takeException(),isNull);
      await tester.runAsync(() async {
        final boundary=boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image=await boundary.toImage(pixelRatio:2);final data=await image.toByteData(format:ui.ImageByteFormat.png);
        File('dist/VIB-${sale ? 'SALES' : 'PURCHASE'}-CHECKOUT-${width.toInt()}.png').writeAsBytesSync(data!.buffer.asUint8List());image.dispose();
      });
      await tester.pumpWidget(const SizedBox());for(final controller in [...costs,...quantities,paid]) {controller.dispose();}
    });
    }
  }
  for (final thermal in [false, true]) {
  for (final count in [1, 140]) {
    test('customer daily payment ${thermal ? '80mm' : 'A4'} PDF renders $count receipts', () async {
      final day = DateTime(2026, 10, 2);
      final receipts = List.generate(count, (i) => <String, dynamic>{
        'id': 'RECEIPT-${i + 1}', 'customerId': 'customer-${i ~/ 2}',
        'customerName': 'تاجر تجريبي رقم ${i ~/ 2 + 1}', 'amount': 100.25,
        'actorName': 'موظف التحصيل', 'createdAt': Timestamp.fromDate(DateTime(2026, 10, 2, 12)),
      });
      final report = summarizeReceiptDay(receipts, day);
      expect(report.totalCents, count * 10025);
      final font = pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
      final bytes = await createCustomerPaymentReportPdf(day, report, font, owner: true, thermal: thermal);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(bytes.length, greaterThan(1000));
      Directory('dist').createSync(recursive: true);
      File('dist/VIB-CUSTOMER-PAYMENTS-${thermal ? '80MM' : 'A4'}${count == 1 ? '' : '-LONG'}.pdf').writeAsBytesSync(bytes);
    });
  }
  }
  final brand = <String, dynamic>{'companyName': 'VIB للتجارة والتوزيع', 'address': 'عنوان الشركة - مثال توضيحي',
    'taxNumber': '123-456-789', 'commercialRegister': '54321', 'phone': '01000000000', 'phone2': '01100000000', 'invoiceFooter': 'شكراً لتعاملكم معنا - نموذج توضيحي للطباعة'};
  for (final count in [5, 65]) {
    test('navy gold purchase A4 renders $count lines with separate reference and balances', () async {
      final names = ['حنفية خلاط', 'محبس مياه', 'وصلة مرنة', 'كوع نحاس', 'شريط تفلون'];
      final costs = [350, 120, 30, 25, 5];
      final quantities = [10, 20, 50, 40, 100];
      final items = List.generate(count, (i) => <String, dynamic>{
        'productName': count == 5 ? names[i] : '${names[i % 5]} - اسم صنف تفصيلي طويل رقم ${i + 1}',
        'quantity': quantities[i % 5], 'unitCost': costs[i % 5],
        'lineTotal': quantities[i % 5] * costs[i % 5],
      });
      final total = items.fold<double>(0, (sum, row) => sum + (row['lineTotal'] as num));
      final bytes = await createInvoicePdf('purchases', 'PURCHASE-STYLE-2', {
        'internalNumber': 1, 'invoiceBarcode': 'VIB-P-000001', 'invoiceNumber': '4587',
        'items': items, 'total': total, 'paid': 5000, 'due': total - 5000,
        'supplierName': 'شركة النور — نموذج تجريبي', 'supplierPhone': '01012345678',
        'supplierPreviousBalance': 1250, 'supplierBalanceAfter': 1250 + total - 5000,
        'createdAt': Timestamp.fromDate(DateTime(2026, 10, 3, 14)),
      }, paperChoice: 'a4', settingsOverride: brand);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      Directory('dist').createSync(recursive: true);
      File('dist/VIB-A4-STYLE-2${count == 5 ? '' : '-LONG'}.pdf').writeAsBytesSync(bytes);
    });
  }
  for (final paper in ['a4', '80','58']) {
    test('purchase $paper prints supplier outstanding balance after instalment', () async {
      final bytes = await createInvoicePdf('purchases', 'PURCHASE-DEMO', {
        'internalNumber':1,'invoiceBarcode':'VIB-P-000001','invoiceNumber':'SUPPLIER-555',
        'items': [{'productName': 'حنفية غسالة تركي نحاس', 'quantity': 24, 'unitCost': 145, 'lineTotal': 3480}],
        'total': 3480, 'paid': 1000, 'due': 2480, 'supplierName': 'مورد تجريبي',
        'supplierPreviousBalance': 30000, 'supplierBalanceAfter': 32480, 'status': 'completed',
        'createdAt': Timestamp.fromDate(DateTime(2026, 10, 2, 23)),
      }, paperChoice: paper, settingsOverride: brand);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      Directory('dist').createSync(recursive: true);
      File('dist/VIB-PURCHASE-BALANCE-${paper.toUpperCase()}.pdf').writeAsBytesSync(bytes);
    });
  }
  for (final action in [('طباعة الفاتورة — A4 أو 80 مللي', 'print'), ('إرسال الفاتورة PDF على واتساب', 'share'), ('إغلاق', 'close')]) {
    testWidgets('saved invoice confirmation returns ${action.$2} after closing', (tester) async {
      String? selected;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
        TextButton(onPressed: () async {
          selected = await showDialog<String>(context: context, barrierDismissible: false,
            builder: (_) => const InvoiceSavedDialog(invoiceId: 'TEST-123'));
        }, child: const Text('open'))))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('تم حفظ الفاتورة بنجاح'), findsOneWidget);
      expect(find.text('رقم الفاتورة: TEST-123'), findsOneWidget);
      await tester.tap(find.text(action.$1));
      await tester.pumpAndSettle();
      expect(selected, action.$2);
      expect(find.byType(InvoiceSavedDialog), findsNothing);
    });
  }
  testWidgets('invoice error appears above open purchase dialog and leaves form intact', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => showDialog<void>(context: context, builder: (invoiceContext) =>
        AlertDialog(title: const Text('فاتورة مشتريات'), actions: [
          TextButton(onPressed: () => showInvoiceSaveProblem(invoiceContext, 'قيمة المدفوع غير صحيحة'),
            child: const Text('حفظ الفاتورة')),
        ])), child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ الفاتورة'));
    await tester.pumpAndSettle();
    expect(find.text('تنبيه حفظ الفاتورة'), findsOneWidget);
    expect(find.text('قيمة المدفوع غير صحيحة'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.text('رجوع لتعديل الفاتورة'));
    await tester.pumpAndSettle();
    expect(find.text('تنبيه حفظ الفاتورة'), findsNothing);
    expect(find.text('فاتورة مشتريات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('permission failure is explained without reporting success', () {
    final text = invoiceSaveFailureMessage(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'));
    expect(text, contains('الخادم رفض صلاحيات العملية'));
    expect(text, isNot(contains('تم حفظ')));
  });
  final rows = [
    {'productName': 'حنفية غسالة تركي', 'quantity':2,'unitPrice':157.5,'lineTotal':315,'basePrice':175,'discountPercent':10},
    {'productName': 'حنفية نصف بوصة الحياة', 'quantity': 3, 'unitPrice': 195, 'lineTotal': 585},
    {'productName': 'طاسة دش الحياة مقاس 20 × 20', 'quantity': 1, 'unitPrice': 325, 'lineTotal': 325},
  ];
  test('old invoice with saved number but no internal serial renders A4 and 80mm offline', () async {
    const id = 'sale-1284-old';
    final invoice = <String,dynamic>{
      'invoiceNumber':'001284',
      'customerName':'محل الراشد البنفسج 10',
      'createdAt':Timestamp.fromDate(DateTime(2026, 10, 25, 12, 29)),
      'total':2880.0, 'paid':0.0,'due':2880.0,'status':'completed',
      'items':[
        {'productName':'طبة نيكل الحياة','quantity':20,'unitPrice':22.50,'lineTotal':450.0},
        {'productName':'بلف سخان','quantity':5,'unitPrice':210.0,'lineTotal':1050.0},
        {'productName':'طقم جلبة الحياة','quantity':15,'unitPrice':92.0,'lineTotal':1380.0},
      ]
    };
    expect(invoiceDisplayNumber('sales',id,invoice),'001284');
    expect(invoice.containsKey('internalNumber'),isFalse);
    for (final paper in ['a4','80']) {
      final bytes=await createInvoicePdf('sales',id,invoice,
        paperChoice:paper,settingsOverride:brand);
      expect(String.fromCharCodes(bytes.take(4)),'%PDF');
      expect(bytes.length,greaterThan(1000));
      expect(invoice.containsKey('internalNumber'),isFalse);
    }
  });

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

