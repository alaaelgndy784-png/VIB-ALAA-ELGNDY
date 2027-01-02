import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/main.dart';

void main(){
  test('backup warning begins after two complete days',(){
    final start=DateTime(2027,1,1,10);
    expect(vibBackupWarningDue(start.add(const Duration(hours:47,minutes:59)),start),false);
    expect(vibBackupWarningDue(start.add(const Duration(hours:48)),start),true);
    expect(vibBackupWarningDue(start,start),false);
  });
  test('employee display does not substitute internal identifier or phone for name',(){
    expect(vibStaffDisplayName({'name':'+201012345678','phone':'+201012345678'}),'اسم غير مسجل');
    expect(vibStaffDisplayName({'name':'مجدي علاء','phone':'+201012345678'}),'مجدي علاء');
    expect(vibStaffDisplayPhone({}),'رقم غير مسجل');
    expect(vibStaffDisplayPhone({'phone':'+201012345678'}),'+201012345678');
  });
  test('Arabic OCR selects labelled cheque fields and normalizes digits',(){
    final fields=parseChequeScan('رقم الشيك: ١٠٠٠٩٥٢٤٩٤٠\nاسم المستفيد: شركة الحياة\nبنك مصر\nالمبلغ: ١٢٥٬٠٠٠٫٥٠\nتاريخ الاستحقاق: ٢٥/٠١/٢٠٢٧');
    expect(fields.number,'10009524940');
    expect(fields.party,'شركة الحياة');
    expect(fields.bank,'بنك مصر');
    expect(fields.amount,'125000.50');
    expect(fields.due,DateTime(2027,1,25));
  });
  test('ambiguous numbers and invalid dates do not populate cheque fields',(){
    final fields=parseChequeScan('Account 12345678945678\nRouting 99887766\nتاريخ الاستحقاق: 31/02/2027\nالمبلغ: 10\nAmount: 20');
    expect(fields.number,isNull);
    expect(fields.due,isNull);
    expect(fields.amount,isNull);
  });
  testWidgets('purchase column labels stay in one compact row at high scale',(tester)async{
    tester.view.physicalSize=const Size(320,720);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:MediaQuery(
      data:const MediaQueryData(textScaler:TextScaler.linear(2.0)),
      child:const Align(alignment:Alignment.topCenter,child:InvoiceCompactTableHeader(showSellingPrice:true))))));
    expect(find.text('سعر البيع'),findsOneWidget);
    expect(find.text('سعر الشراء'),findsOneWidget);
    expect(find.text('الكمية'),findsOneWidget);
    expect(tester.getSize(find.byType(InvoiceCompactTableHeader)).height,lessThan(50));
    expect(tester.takeException(),isNull);
  });
  testWidgets('stock reorder names are numbered, dense and safely selectable at narrow width',(tester)async{
    tester.view.physicalSize=const Size(320,720);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    bool? changed;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:MediaQuery(
      data:const MediaQueryData(textScaler:TextScaler.linear(1.25)),
      child:Directionality(textDirection:TextDirection.rtl,child:Column(children:[
        VibStockReorderCompactRow(number:1,name:'خرطوم ١.٥ أسود وذهبي',sold:0,stock:-4,suggested:0),
        VibStockReorderCompactRow(number:2,name:'خلاط حوض طويل كروم',sold:15,stock:2,suggested:13,
          onChanged:(value)=>changed=value),
        const VibStockReorderCompactRow(number:3,name:'مجموعة خلاطات طويلة بألوان متعددة للحمام والمطبخ',
          sold:20,stock:5,suggested:15,requested:12),
      ]))))));
    expect(find.text('1. خرطوم ١.٥ أسود وذهبي'),findsOneWidget);
    expect(find.text('رصيد: -4'),findsOneWidget);
    expect(find.text('طلب: 12'),findsOneWidget);
    expect(tester.getSize(find.byType(VibStockReorderCompactRow).first).height,lessThan(76));
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).onChanged,isNull);
    await tester.tap(find.byType(Checkbox).at(1));
    expect(changed,true);
    expect(tester.takeException(),isNull);
  });
}
