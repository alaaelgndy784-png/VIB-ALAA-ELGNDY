import 'package:flutter_test/flutter_test.dart';
import 'package:vib_sales/sale_price_floor.dart';

void main() {
  double choose({double catalog=135, num? cost=100, double? last=120,
      double? base, bool changed=false, bool editable=true}) =>
    customerRepeatSalePrice(catalogPrice:catalog,currentCost:cost,
      lastPrice:last,lastBasePrice:base,productEditedSinceSale:changed,
      canEditPrice:editable);

  test('reuses last customer price without a new catalog increase', () {
    expect(choose(),120);
    expect(choose(base:135,changed:true),120);
  });
  test('new catalog increase supersedes an old customer price', () {
    expect(choose(changed:true),135);
    expect(choose(catalog:145,base:135,changed:true),145);
  });
  test('price below current cost is not reused', () {
    expect(choose(cost:125),135);
    expect(choose(catalog:110,cost:125),125);
    expect(choose(catalog:110,cost:125.005),125.01);
  });
  test('new customer uses catalog price', () {
    expect(choose(last:null),135);
  });
  test('employee with locked catalog price can reuse safe discounts', () {
    expect(choose(editable:false),120);
    expect(choose(catalog:110,editable:false),110);
    final unsafe=choose(catalog:110,cost:125,editable:false);
    expect(belowCostSaleMessage(productName:'X',unitPrice:unsafe,unitCost:125),isNotNull);
  });
}
