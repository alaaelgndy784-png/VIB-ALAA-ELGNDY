import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vib_sales/main.dart';
import 'package:vib_sales/profit_loss_totals.dart';

const sale = ProfitLossLine(isReturn: false, hasCost: true,
  revenueCents: 100000, knownCostCents: 60000);
const returned = ProfitLossLine(isReturn: true, hasCost: true,
  revenueCents: -25000, knownCostCents: -15000);

void main() {
  test('statement reconciles sales, returns, saved costs and expenses in piastres', () {
    final t = ProfitLossTotals.calculate([sale, returned], 8000);
    expect(t.salesCents, 100000);
    expect(t.salesReturnsCents, 25000);
    expect(t.netSalesCents, 75000);
    expect(t.soldCostCents, 60000);
    expect(t.returnedCostCents, 15000);
    expect(t.knownNetCostCents, 45000);
    expect(t.grossProfitCents, 30000);
    expect(t.netProfitCents, 22000);
    expect(t.resultLabel, 'صافي الربح');
    final rows = profitLossStatementRows(t);
    expect(rows.map((r) => r.cents), [100000, -25000, 75000, 60000, -15000, 45000, 30000, -8000, 22000]);
    expect(rows.last.label, 'صافي الربح');
  });
  test('expense-only day is a loss, and return-only day reverses cost once', () {
    final expenses = ProfitLossTotals.calculate([], 765);
    expect(expenses.netProfitCents, -765);
    expect(expenses.resultLabel, 'صافي الخسارة');
    expect(profitLossStatementRows(expenses).last.cents, -765);
    final refunds = ProfitLossTotals.calculate([returned], 0);
    expect(refunds.netSalesCents, -25000);
    expect(refunds.knownNetCostCents, -15000);
    expect(refunds.grossProfitCents, -10000);
    expect(refunds.netProfitCents, -10000);
    expect(ProfitLossTotals.calculate([], 0).netProfitCents, 0);
  });
  test('missing transaction cost makes profit incomplete, not a fabricated profit', () {
    const unknown = ProfitLossLine(isReturn: false, hasCost: false,
      revenueCents: 10000, knownCostCents: 0);
    final t = ProfitLossTotals.calculate([sale, unknown], 1000);
    expect(t.netSalesCents, 110000);
    expect(t.knownNetCostCents, 60000);
    expect(t.missingCostCount, 1);
    expect(t.grossProfitCents, isNull);
    expect(t.netProfitCents, isNull);
    expect(profitLossStatementRows(t).last.cents, isNull);
  });
  test('full day shortcut includes the last selected day', () {
    final last = profitFullDayLastMinute(DateTime(2026, 12, 23));
    expect(last, DateTime(2026, 12, 23, 23, 59));
    expect(profitPeriodQueryEnd(last, custom: true), DateTime(2026, 12, 24));
  });
  testWidgets('owner banner displays both names and keeps the action on a narrow phone and tablet', (tester) async {
    var taps = 0;
    for (final width in [320.0, 600.0]) {
      tester.view.physicalSize = Size(width, 720);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Directionality(
        textDirection: TextDirection.rtl,
        child: DashboardWelcome(owner: true, name: 'owner', actions:
          IconButton(icon: const Icon(Icons.notifications), onPressed: () => taps++))))));
      await tester.pump();
      expect(find.text('VIB Manager'), findsOneWidget);
      expect(find.text('علاء الجندي'), findsOneWidget);
      expect(find.byKey(const ValueKey('vib-manager-brand-banner')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.notifications));
      await tester.pump();
    }
    expect(taps, 2);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
