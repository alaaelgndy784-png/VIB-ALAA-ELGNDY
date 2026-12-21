import 'package:flutter_test/flutter_test.dart';
import '../lib/moving_weighted_average.dart';

void main() {
  test('weighted average uses actual remaining quantity, not arithmetic mean', () {
    expect(movingWeightedAverage(oldQuantity:5,oldCost:1730,newQuantity:5,newCost:1250),1490);
    expect(movingWeightedAverage(oldQuantity:50,oldCost:100,newQuantity:20,newCost:130),closeTo(108.5714285714,1e-8));
  });
  test('successive purchases use previous moving average after sales', () {
    final first = movingWeightedAverage(oldQuantity:10,oldCost:100,newQuantity:10,newCost:200)!;
    expect(first,150);
    expect(movingWeightedAverage(oldQuantity:4,oldCost:first,newQuantity:6,newCost:100),120);
  });
  test('empty or negative inventory uses incoming purchase price', () {
    expect(movingWeightedAverage(oldQuantity:0,oldCost:null,newQuantity:10,newCost:200),200);
    expect(movingWeightedAverage(oldQuantity:-4,oldCost:100,newQuantity:10,newCost:200),200);
  });
  test('invalid historical or new cost is not silently substituted', () {
    expect(movingWeightedAverage(oldQuantity:1,oldCost:null,newQuantity:1,newCost:200),isNull);
    expect(movingWeightedAverage(oldQuantity:1,oldCost:100,newQuantity:1,newCost:double.nan),isNull);
    expect(movingWeightedAverage(oldQuantity:1,oldCost:100,newQuantity:0,newCost:200),isNull);
  });
  test('customer return uses the original cost rather than latest purchase', () {
    final p=<String,dynamic>{'purchasePrice':150,'purchaseCostMethod':'weightedAverage','lastPurchaseId':'P','averageCostPurchaseId':'P'};
    expect(weightedSaleReturnFields(p,5,5,100)['purchasePrice'],125);
    expect(weightedSaleReturnFields(p,5,5,null)['averageCostNeedsReview'],true);
    expect(weightedReturnedUnitCost([{'quantity':2,'purchasePriceAtSale':100},{'quantity':3,'purchasePriceAtSale':200}]),160);
  });
  test('separate latest purchase price and average and detect legacy writes', () {
    final p = <String,dynamic>{'purchasePrice':100,'name':'A'};
    final fields=weightedPurchaseFields(p,10,10,200,'purchase1');
    final next={...p,...fields,'lastPurchaseId':'purchase1'};
    expect(next['purchasePrice'],150);
    expect(lastActualPurchaseCost(next),200);
    expect(weightedCostNeedsReview(next),false);
    expect(weightedCostNeedsReview({...next,'lastPurchaseId':'old-app'}),true);
    expect(weightedCostNeedsReview({...next,'averageCostNeedsReview':true}),true);
    expect(()=>requireMovingWeightedAverage({...next,'averageCostNeedsReview':true},1,1,100),throwsStateError);
  });
}
