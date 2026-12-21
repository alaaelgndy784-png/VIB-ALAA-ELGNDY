import 'package:flutter_test/flutter_test.dart';
import 'package:vib_sales/catalog_invoice_details.dart';

void main() {
  test('finds catalog name, code, document id and Arabic-digit barcode', () {
    final codes = catalogProductCodes({'code':'MX-01','barcode':'622123','sku':'PL-99'});
    expect(catalogProductMatches('خلاط حوض', 'abc', codes, 'خلاط MX-01'), isTrue);
    expect(catalogProductMatches('خلاط حوض', 'abc', codes, '٦٢٢١٢٣'), isTrue);
    expect(catalogProductMatches('خلاط حوض', 'abc', codes, 'ABC'), isTrue);
    expect(catalogProductMatches('خلاط حوض', 'abc', codes, 'absent'), isFalse);
  });
  test('tier prices respect missing data, invalid values and cost floor', () {
    expect(catalogPriceLevels({'price':150,'price2':'١٣٠','price3':double.nan}), [150.0,130.0,null]);
    expect(catalogPriceValue('١٢٫٥'), 12.5);
    expect(catalogPriceValue('-5'), isNull);
    expect(catalogTierIsUsable(100, 110), isFalse);
    expect(catalogTierIsUsable(120, null), isFalse);
    expect(catalogTierIsUsable(120, 110), isTrue);
  });
  test('weighted cost is only available with valid inventory and prices', () {
    expect(catalogWeightedCost(oldQuantity:100,oldCost:135,newQuantity:20,newCost:120), 132.5);
    expect(catalogWeightedCost(oldQuantity:0,oldCost:null,newQuantity:20,newCost:120), 120);
    expect(catalogWeightedCost(oldQuantity:100,oldCost:null,newQuantity:20,newCost:120), isNull);
    expect(catalogWeightedCost(oldQuantity:-1,oldCost:135,newQuantity:20,newCost:120), isNull);
  });
}
