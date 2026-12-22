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
  test('inventory filters distinguish sold out, negative, low and expiry', () {
    final now=DateTime(2026,12,21,15);
    final product={'reorderLevel':5,'expiryDate':'2026-12-20'};
    expect(catalogMatchesStockFilter('empty',0,product,now),isTrue);
    expect(catalogMatchesStockFilter('empty',-1,product,now),isFalse);
    expect(catalogMatchesStockFilter('negative',-1,product,now),isTrue);
    expect(catalogMatchesStockFilter('low',5,product,now),isTrue);
    expect(catalogMatchesStockFilter('low',0,product,now),isFalse);
    expect(catalogMatchesStockFilter('expired',4,product,now),isTrue);
    expect(catalogMatchesStockFilter('expiring',4,{'expiryDate':'2027-01-20'},now),isTrue);
    expect(catalogMatchesStockFilter('expired',4,{},now),isFalse);
    expect(catalogExpiryDay('2026-02-30'),isNull);
    expect(catalogReorderLevel('-2'),isNull);
  });
  test('weighted cost is only available with valid inventory and prices', () {
    expect(catalogWeightedCost(oldQuantity:100,oldCost:135,newQuantity:20,newCost:120), 132.5);
    expect(catalogWeightedCost(oldQuantity:0,oldCost:null,newQuantity:20,newCost:120), 120);
    expect(catalogWeightedCost(oldQuantity:100,oldCost:null,newQuantity:20,newCost:120), isNull);
    expect(catalogWeightedCost(oldQuantity:-1,oldCost:135,newQuantity:20,newCost:120), isNull);
  });
  test('multiple barcode aliases preserve leading zeroes and deduplicate normalized codes', () {
    final parsed = catalogParseBarcodes('00123\n٠٠١٢٣،0456\n00099', primary: '0456');
    expect(parsed, ['00123', '00099']);
    final product = {'barcode': '0456', 'additionalBarcodes': parsed};
    expect(catalogExtraBarcodes(product), ['00123', '00099']);
    expect(catalogProductMatches('صنف', 'id', catalogProductCodes(product), '٠٠٠٩٩'), isTrue);
    expect(catalogExtraBarcodes({'barcode':'01'}), isEmpty);
    expect(catalogExtraBarcodes({'barcode':'01','additionalBarcodes':['01','٢٢','22']}), ['٢٢']);
  });
}
