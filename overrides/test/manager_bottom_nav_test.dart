import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/main.dart';

void main() {
  testWidgets('manager navigation uses equal-width targets, bold labels and level icons',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final taps = <int>[];
    for (final width in [320.0, 360.0, 564.0]) {
      tester.view.physicalSize = Size(width, 800);
      for (final scale in [1.0, 1.25, 1.6]) {
        await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(bottomNavigationBar: VibManagerBottomNav(
              onDestinationSelected: taps.add,
            )),
          ),
        ));
        await tester.pump();
        final firstButton = find.byKey(const ValueKey('vib-manager-nav-0'));
        final firstIcon = find.byKey(const ValueKey('vib-manager-nav-icon-0'));
        final firstLabel = find.byKey(const ValueKey('vib-manager-nav-label-0'));
        final firstText = tester.widget<Text>(firstLabel);
        final iconSize = tester.widget<Icon>(firstIcon).size!;
        expect(iconSize, greaterThanOrEqualTo(30));
        expect(firstText.style!.fontWeight, FontWeight.w900);
        // The test engine may use the very wide Ahem fallback font.
        expect(firstText.style!.fontSize, greaterThan(0));
        if (width >= 564) expect(firstText.style!.fontSize, greaterThan(11));
        for (var i = 0; i < 5; i++) {
          final button = find.byKey(ValueKey('vib-manager-nav-$i'));
          final icon = find.byKey(ValueKey('vib-manager-nav-icon-$i'));
          final label = find.byKey(ValueKey('vib-manager-nav-label-$i'));
          final text = tester.widget<Text>(label);
          expect(tester.getSize(button).width, closeTo(width / 5, 0.05));
          expect(tester.getSize(button), tester.getSize(firstButton));
          expect(tester.getCenter(icon).dy, closeTo(tester.getCenter(firstIcon).dy, 0.01));
          expect(tester.getTopLeft(label).dy, closeTo(tester.getTopLeft(firstLabel).dy, 0.01));
          expect(tester.widget<Icon>(icon).size, iconSize);
          expect(text.style!.fontSize, firstText.style!.fontSize);
          expect(text.style!.fontWeight, FontWeight.w900);
          expect(text.style!.color, homeGold);
          expect(text.data, VibManagerBottomNav.labels[i]);
          expect(tester.getSize(label).width, lessThanOrEqualTo(width / 5));
        }
        expect(tester.getCenter(firstButton).dx,
            greaterThan(tester.getCenter(find.byKey(const ValueKey('vib-manager-nav-4'))).dx));
        expect(tester.takeException(), isNull);
      }
    }
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byKey(ValueKey('vib-manager-nav-$i')));
      await tester.pump();
    }
    expect(taps, [0, 1, 2, 3, 4]);
  });
}
