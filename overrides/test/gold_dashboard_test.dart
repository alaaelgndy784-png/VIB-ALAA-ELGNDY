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
}
