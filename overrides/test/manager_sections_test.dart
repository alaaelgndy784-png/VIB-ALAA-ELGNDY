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
    Future<void> showSettings(double width, double height) async {
      tester.view.physicalSize = Size(width, height);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.25)),
          child: child!,
        ),
        home: const Scaffold(backgroundColor: Colors.black, body: Management()),
      ));
      await tester.pumpAndSettle();
    }

    final names = ['حجم الخط', 'الموظفون والصلاحيات', 'تحصيلات الموظفين',
      'الفروع والمخزون', 'جرد المخزون', 'مراجعة سلامة الحسابات والمخزون',
      'نواقص المخزون وطلبات الشراء', 'عرض فواتير المبيعات',
      'عرض فواتير المشتريات', 'إرجاع فاتورة مبيعات', 'إرجاع فاتورة مشتريات',
      'فواتير المرتجع – طباعة وإرسال', 'جيديا — روابط الدفع بالكارت',
      'الصندوق', 'المصروفات', 'عرض حركة المتجر', 'تقرير الأرباح', 'تقرير بيع وشراء المنتج',
      'سجل حركات الحسابات', 'الإعدادات والطباعة', 'معالجة البيانات',
      'تصفير البرنامج', 'تسجيل الخروج'];
    // Give the complete menu enough height to mount all actual controls while
    // testing the supported phone widths and 125% font scaling.
    for (final width in [320.0, 360.0, 564.0]) {
      await showSettings(width, 3600);
      final actual = tester.widgetList<VibGoldMenuTile>(find.byType(VibGoldMenuTile))
          .map((tile) => tile.title).toList();
      expect(actual, names);
      for (final name in names) {
        final tile = find.byKey(ValueKey('vib-management-$name'));
        expect(tile, findsOneWidget, reason: 'Missing settings tile: $name');
        final label = find.descendant(of: tile, matching: find.byType(Text));
        expect(tester.widget<Text>(label).style!.color, Colors.white);
        expect(tester.widget<Text>(label).style!.fontWeight, FontWeight.w900);
        expect(find.descendant(of: tile, matching: find.byType(ShaderMask)), findsNWidgets(2));
        expect(find.descendant(of: tile, matching: find.byType(VibGoldPanel)), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }

    // Now check the real phone-sized viewport can reach both ends of the menu.
    await showSettings(320, 800);
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vib-management-تسجيل الخروج')).hitTestable(), findsOneWidget);
    scrollable.position.jumpTo(0);
    await tester.pumpAndSettle();
    final font = find.byKey(const ValueKey('vib-management-حجم الخط'));
    expect(font.hitTestable(), findsOneWidget);
    await tester.tap(font);
    await tester.pumpAndSettle();
    expect(find.byType(VibFontSizePage), findsOneWidget);
    expect(find.text('معاينة الخط'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
