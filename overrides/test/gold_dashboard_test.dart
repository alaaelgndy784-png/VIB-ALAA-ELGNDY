import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
  testWidgets('all golden tiles independently tappable in employee layout',(tester)async{
    tester.view.physicalSize=const Size(360,940); tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final sections=vibManagerSections('staff','main',(_,__){});
    final tapped=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:VibGoldDashboard(staff:true,sections:sections,onOpen:(section)=>tapped.add(section.id))))));
    await tester.pump();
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
    expect(find.text('علاء الجندي'),findsOneWidget);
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
    expect(tester.widget<Text>(find.text('المبيعات')).style!.fontWeight,FontWeight.w800);
    expect(tester.widget<Text>(find.text('اعتماد\nالفواتير')).style!.fontWeight,FontWeight.w900);
    await tester.tap(find.text('اعتماد\nالفواتير'));
    await tester.tap(find.text('اعتماد\nالسندات'));
    expect(tapped,['invoice','receipt']);
    expect(tester.takeException(),isNull);
  });
}
