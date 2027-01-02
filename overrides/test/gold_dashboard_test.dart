import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vib_sales/main.dart';

void main(){
  test('unassigned staff sections denied, only explicit boolean true granted',(){
    expect(vibSectionPermissions(null).values.every((v)=>!v),isTrue);
    expect(vibHasSectionAccess({'role':'employee','active':true},'sales'),isFalse);
    final profile={'role':'employee','active':true,'sectionPermissions':{'sales':true,'cash':'true','staff':false}};
    expect(vibHasSectionAccess(profile,'sales'),isTrue);
    expect(vibHasSectionAccess(profile,'cash'),isFalse);
    expect(vibHasSectionAccess(profile,'staff'),isFalse);
    expect(vibHasSectionAccess({...profile,'active':false},'sales'),isFalse);
  });
  test('staff services can be revoked independently without opening other sections',(){
    final p=<String,dynamic>{'role':'employee','active':true,'sectionPermissions':{'staff':true,'cash':true,'staff.chat':false}};
    expect(vibHasSectionAccess(p,'staff.visits'),isTrue);
    expect(vibHasSectionAccess(p,'staff.chat'),isFalse);
    final grants=vibSectionPermissions(p);
    vibSetStaffService(grants,'staff.visits',false);
    expect(grants['staff'],isFalse);
    vibSetStaffService(grants,'staff.chat',true);
    expect(grants['staff'],isTrue);
    expect(grants['staff.visits'],isFalse);
    expect(grants['sales'],isFalse);
    vibSetStaffSection(grants,'cash',false);
    expect(grants['cash.report'],isFalse);
    expect(grants['cash.receipts'],isFalse);
  });
  testWidgets('all golden tiles independently tappable in employee layout',(tester)async{
    tester.view.physicalSize=const Size(360,940); tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final sections=vibManagerSections('staff','main',(_,__){});
    final tapped=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:VibGoldDashboard(staff:true,sections:sections,onOpen:(section)=>tapped.add(section.id))))));
    await tester.pump();
    expect(find.text('ALAA ELGNDY'),findsOneWidget);
    expect(find.text('132-148'),findsOneWidget);
    expect(find.text('482-117-702'),findsOneWidget);
    for(final section in sections){
      final tile=find.byKey(ValueKey('vib-section-${section.id}'));
      await tester.ensureVisible(tile); await tester.tap(tile);
    }
    expect(tapped,sections.map((s)=>s.id).toList());
    expect(tester.takeException(),isNull);
  });
  testWidgets('manager summary and approvals precede the original ten tiles',(tester)async{
    tester.view.physicalSize=const Size(360,940); tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final tapped=<String>[];
    final sections=vibManagerSections('manager','main',(_,__){});
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:
      VibGoldManagerHomeLayout(
        summary:const SizedBox(key:ValueKey('summary'),height:240),
        approvals:const SizedBox(key:ValueKey('approval'),height:90),
        tiles:VibGoldDashboard(showHeader:false,sections:sections,onOpen:(s)=>tapped.add(s.id)),
      ))));
    await tester.pump();
    expect(find.text('ALAA ELGNDY'),findsOneWidget);
    expect(find.text('132-148'),findsOneWidget);
    expect(find.text('482-117-702'),findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('vib-gold-manager-header'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('summary'))).dy));
    expect(tester.getTopLeft(find.byKey(const ValueKey('summary'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('approval'))).dy));
    expect(tester.getTopLeft(find.byKey(const ValueKey('approval'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('vib-section-sales'))).dy));
    for(final section in sections){
      final tile=find.byKey(ValueKey('vib-section-${section.id}'));
      await tester.ensureVisible(tile); await tester.tap(tile);
    }
    expect(tapped,sections.map((s)=>s.id).toList());
    expect(tester.takeException(),isNull);
  });
  testWidgets('compact dates and owner details fit narrow and wide displays', (tester) async {
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final clicked=<String>[];
    for(final width in [320.0,360.0,564.0]){
      tester.view.physicalSize=Size(width,800);
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:Directionality(
        textDirection:TextDirection.rtl,
        child:Column(children:[
          const VibGoldHeader(),
          Padding(padding:const EdgeInsets.all(16),child:VibCompactDashboardDateRange(
            from:DateTime(2026,12,25),to:DateTime(2026,12,26),
            onFrom:()=>clicked.add('from'),onTo:()=>clicked.add('to'))),
        ]),
      ))));
      await tester.pump();
      expect(find.text('ALAA ELGNDY'),findsOneWidget);
      expect(find.text('سجل تجاري:'),findsOneWidget);
      expect(find.text('132-148'),findsOneWidget);
      expect(find.text('بطاقة ضريبية:'),findsOneWidget);
      expect(find.text('482-117-702'),findsOneWidget);
      expect(find.text('25/12/2026'),findsOneWidget);
      expect(find.text('26/12/2026'),findsOneWidget);
      final from=find.byKey(const ValueKey('dashboard-from-date'));
      final to=find.byKey(const ValueKey('dashboard-to-date'));
      expect(tester.getSize(from).height,lessThanOrEqualTo(42));
      expect(tester.getSize(to).height,lessThanOrEqualTo(42));
      await tester.tap(from);await tester.tap(to);
      expect(tester.takeException(),isNull);
    }
    expect(clicked,['from','to','from','to','from','to']);
  });
  test('application body, labels and titles have clear heavy weights',(){
    final theme=vibReadableTextTheme(ThemeData.dark().textTheme);
    expect(theme.bodyLarge!.fontWeight,FontWeight.w700);
    expect(theme.bodyMedium!.fontWeight,FontWeight.w700);
    expect(theme.labelLarge!.fontWeight,FontWeight.w700);
    expect(theme.titleLarge!.fontWeight,FontWeight.w800);
  });
  testWidgets('ornate approval cards and thick financial captions fit narrow phones',(tester)async{
    tester.view.physicalSize=const Size(320,800);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final tapped=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Directionality(textDirection:TextDirection.rtl,
      child:Column(children:[
        SizedBox(height:108,child:Row(children:[
          Expanded(child:DashboardActionTile(title:'اعتماد فواتير المبيعات',icon:Icons.fact_check,
            accent:Colors.amber,onTap:()=>tapped.add('invoice'))),
          const SizedBox(width:8),
          Expanded(child:DashboardActionTile(title:'اعتماد سندات القبض',icon:Icons.approval_outlined,
            accent:Colors.amber,onTap:()=>tapped.add('receipt'))),
        ])),
        VibGoldPanel(child:Row(children:[
          for(final label in ['المبيعات','المشتريات','السداد','صافي الخسارة'])
            Expanded(child:Column(children:[vibDashboardMetricLabel(label),vibDashboardMetricAmount('-1234567.89',Colors.amber)])),
        ])),
      ])))));
    expect(tester.widget<Text>(find.text('المبيعات')).style!.fontWeight,FontWeight.w900);
    expect(tester.widget<Text>(find.text('اعتماد\nالفواتير')).style!.fontWeight,FontWeight.w900);
    await tester.tap(find.text('اعتماد\nالفواتير'));
    await tester.tap(find.text('اعتماد\nالسندات'));
    expect(tapped,['invoice','receipt']);
    expect(tester.takeException(),isNull);
  });
  test('font preferences persist only on the device and are bounded',()async{
    SharedPreferences.setMockInitialValues({VibFontSizeController.storageKey:115});
    final controller=VibFontSizeController();
    await controller.restore();
    expect(controller.value,115);
    controller.select(999);expect(controller.value,125);
    await controller.persist();
    final reopened=VibFontSizeController();await reopened.restore();
    expect(reopened.value,125);
    reopened.select(0);expect(reopened.value,80);
    expect(VibRelativeTextScaler(TextScaler.linear(1.2),1.25).scale(20),30);
    controller.dispose();reopened.dispose();
  });
  testWidgets('font settings adjust actual text scaling live and restore default',(tester)async{
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize=const Size(320,800);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final controller=VibFontSizeController();
    await controller.restore();
    await tester.pumpWidget(MaterialApp(
      builder:(context,child)=>VibFontSizeScope(controller:controller,child:child!),
      home:Scaffold(body:Directionality(textDirection:TextDirection.rtl,
        child:VibFontSizePage(controller:controller))),
    ));
    double previewScale()=>MediaQuery.textScalerOf(tester.element(find.text('معاينة الخط'))).scale(20);
    expect(previewScale(),20);
    for(var i=0;i<5;i++){
      await tester.tap(find.byTooltip('تكبير الخط'));await tester.pumpAndSettle();
    }
    expect(controller.value,125);expect(previewScale(),25);
    expect((await SharedPreferences.getInstance()).getInt(VibFontSizeController.storageKey),125);
    await tester.tap(find.byTooltip('تصغير الخط'));await tester.pumpAndSettle();
    expect(controller.value,120);
    await tester.ensureVisible(find.text('الحجم الافتراضي'));
    await tester.tap(find.text('الحجم الافتراضي'));await tester.pumpAndSettle();
    expect(controller.value,100);expect(previewScale(),20);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());controller.dispose();
  });

  test('VIB text theme uses bold white bodies and matching gold titles',(){
    final theme=vibReadableTextTheme(ThemeData.dark().textTheme);
    expect(theme.bodyMedium?.color,Colors.white);
    expect(theme.bodyMedium?.fontWeight,FontWeight.w700);
    expect(theme.titleLarge?.color,homeGold);
    expect(theme.titleLarge?.fontWeight,FontWeight.w800);
  });
  testWidgets('front-page financial icon is compact without shrinking labels',(tester)async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(
      child:vibDashboardMetricIcon(dashboardSalesIcon,homeGold)))));
    expect(tester.getSize(find.byType(VibGoldPanel)),const Size(32,32));
    expect(tester.takeException(),isNull);
  });
}
