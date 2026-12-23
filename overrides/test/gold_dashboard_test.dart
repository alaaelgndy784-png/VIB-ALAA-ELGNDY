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
}
