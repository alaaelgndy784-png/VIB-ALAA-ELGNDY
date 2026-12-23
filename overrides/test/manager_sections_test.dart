import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vib_sales/main.dart';

void main() {
  test('business sections have distinct IDs and real action callbacks', () {
    final sections = vibManagerSections('test-user', 'main', (_, __) {});
    expect(sections.map((section) => section.id).toSet().length, 10);
    expect(sections.map((section) => section.id).toList(), [
      'sales', 'purchases', 'stock', 'customers', 'suppliers',
      'cash', 'expenses', 'reports', 'staff', 'settings',
    ]);
    expect(sections.every((section) => section.actions.isNotEmpty), isTrue);
    expect(sections.expand((section) => section.actions).length, 76);
  });

  testWidgets('hub opens a section and its existing invoice page', (tester) async {
    tester.view.physicalSize = const Size(360, 940);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? openedTitle;
    Widget? openedPage;
    void open(String title, Widget page) {
      openedTitle = title;
      openedPage = page;
    }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      Directionality(textDirection: TextDirection.rtl,
        child: SingleChildScrollView(child: VibManagerModuleHub(
          uid: 'test-user', branchId: 'main', openPage: open))))));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('vib-section-sales')));
    expect(openedTitle, 'المبيعات');
    expect(openedPage, isA<VibManagerSectionPage>());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: openedPage!)));
    await tester.tap(find.byKey(const ValueKey('vib-action-sales-1')));
    expect(openedTitle, 'فواتير المبيعات');
    expect(openedPage, isA<Sales>());
    expect(tester.takeException(), isNull);
  });
}
