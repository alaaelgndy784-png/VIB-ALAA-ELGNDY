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

  testWidgets('metallic section tiles have bold white labels and preserve all staff actions', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final original = vibManagerSections('test-user', 'main', (_, __) {})
        .singleWhere((section) => section.id == 'staff');
    expect(original.actions.map((action) => action.title), [
      'الموظفون والصلاحيات', 'تحصيلات الموظفين', 'زيارات الموظفين',
      'تجميع النواقص', 'اعتماد فواتير المبيعات', 'اعتماد سندات القبض',
      'المحادثة مع الموظفين',
    ]);
    final tapped = <String>[];
    final section = VibManagerSection(original.id, original.title, original.icon, [
      for (final action in original.actions)
        VibManagerAction(action.title, action.icon, (_) => tapped.add(action.title)),
    ]);
    for (final width in [320.0, 360.0, 564.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.25)),
          child: child!,
        ),
        home: Scaffold(body: VibManagerSectionPage(section: section)),
      ));
      await tester.pump();
      tapped.clear();
      for (var i = 0; i < section.actions.length; i++) {
        final tile = find.byKey(ValueKey('vib-action-staff-$i'));
        await tester.ensureVisible(tile);
        final label = find.descendant(of: tile, matching: find.byType(Text));
        expect(tester.widget<Text>(label).style!.color, Colors.white);
        expect(tester.widget<Text>(label).style!.fontWeight, FontWeight.w900);
        expect(find.descendant(of: tile, matching: find.byType(ShaderMask)), findsNWidgets(2));
        await tester.tap(tile);
        expect(tester.takeException(), isNull);
      }
      expect(tapped, section.actions.map((action) => action.title).toList());
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('actual advanced settings menu has metallic gold tiles and bold white labels', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [320.0, 360.0, 564.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.25)),
          child: child!,
        ),
        home: const Scaffold(backgroundColor: Colors.black, body: Management()),
      ));
      await tester.pump();
      final names = ['حجم الخط', 'الموظفون والصلاحيات', 'تحصيلات الموظفين',
        'الفروع والمخزون', 'جرد المخزون', 'مراجعة سلامة الحسابات والمخزون',
        'نواقص المخزون وطلبات الشراء', 'عرض فواتير المبيعات',
        'عرض فواتير المشتريات', 'إرجاع فاتورة مبيعات', 'إرجاع فاتورة مشتريات',
        'فواتير المرتجع – طباعة وإرسال', 'جيديا — روابط الدفع بالكارت',
        'الصندوق', 'المصروفات', 'عرض حركة المتجر', 'تقرير الأرباح', 'تقرير بيع وشراء المنتج',
        'سجل حركات الحسابات', 'الإعدادات والطباعة', 'معالجة البيانات',
        'تصفير البرنامج', 'تسجيل الخروج'];
      for (final name in names) {
        final tile = find.byKey(ValueKey('vib-management-$name'));
        await tester.scrollUntilVisible(tile, 180, scrollable: find.byType(Scrollable));
        final label = find.descendant(of: tile, matching: find.byType(Text));
        expect(tester.widget<Text>(label).style!.color, Colors.white);
        expect(tester.widget<Text>(label).style!.fontWeight, FontWeight.w900);
        expect(find.descendant(of: tile, matching: find.byType(ShaderMask)), findsNWidgets(2));
        expect(find.descendant(of: tile, matching: find.byType(VibGoldPanel)), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      // Confirm the first real action still opens its existing page rather than a mock.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('vib-management-حجم الخط')),
        -200, scrollable: find.byType(Scrollable));
      await tester.tap(find.byKey(const ValueKey('vib-management-حجم الخط')));
      await tester.pumpAndSettle();
      expect(find.byType(VibFontSizePage), findsOneWidget);
      expect(find.text('معاينة الخط'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
