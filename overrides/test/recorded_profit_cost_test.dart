import 'package:flutter_test/flutter_test.dart';
import 'package:vib_sales/recorded_profit_cost.dart';

void main() {
  test('cost saved on the invoice is stable after a new purchase', () {
    final savedUnitCost = 1200.0;
    final newerCatalogPrice = 1000.0;
    expect(recordedProfitLineCostCents(5, savedUnitCost), 600000);
    expect(recordedProfitLineCostCents(5, newerCatalogPrice), 500000);
    final revenueCents = 750000;
    expect(revenueCents - recordedProfitLineCostCents(5, savedUnitCost)!, 150000);
  });
  test('legacy missing and invalid costs are not treated as zero', () {
    expect(recordedProfitLineCostCents(3, null), isNull);
    expect(recordedProfitLineCostCents(3, -1), isNull);
    expect(recordedProfitLineCostCents(3, double.nan), isNull);
    expect(recordedProfitLineCostCents(-2, 150), isNull);
    expect(recordedProfitLineCostCents(3, 0), 0);
  });
  test('partial returns subtract the same recorded unit cost and round once', () {
    final saleCost=recordedProfitLineCostCents(6, 23.333)!;
    final returnCost=recordedProfitLineCostCents(2, 23.333)!;
    expect(saleCost, 14000);
    expect(returnCost, 4667);
    expect(saleCost-returnCost, 9333);
  });
}
