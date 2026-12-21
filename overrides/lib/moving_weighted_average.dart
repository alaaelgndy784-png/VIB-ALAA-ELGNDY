// Moving weighted average: only on-hand units contribute to inventory value.
// Negative inventory must not introduce negative weights; incoming units establish
// the next positive inventory balance at their actual unit purchase cost.
double? movingWeightedAverage({required int oldQuantity, required num? oldCost,
    required int newQuantity, required num? newCost}) {
  if (newQuantity <= 0 || newCost == null || !newCost.isFinite || newCost < 0) return null;
  if (oldQuantity <= 0) return newCost.toDouble();
  if (oldCost == null || !oldCost.isFinite || oldCost < 0) return null;
  final total = oldQuantity * oldCost + newQuantity * newCost;
  final result = total / (oldQuantity + newQuantity);
  return result.isFinite && result >= 0 ? result : null;
}

bool usesMovingAverage(Map<String, dynamic> product) =>
    product['purchaseCostMethod'] == 'weightedAverage';

bool weightedCostNeedsReview(Map<String, dynamic> product) =>
    usesMovingAverage(product) &&
    (product['averageCostNeedsReview'] == true ||
     product['averageCostPurchaseId'] != product['lastPurchaseId']);

void requireReviewedWeightedCost(Map<String, dynamic> product) {
  if (weightedCostNeedsReview(product)) {
    throw StateError('راجع متوسط تكلفة الصنف ${product['name'] ?? ''} وصححه من المخزون قبل الحفظ؛ تغيرت تكلفة الشراء من مصدر آخر.');
  }
}

double requireMovingWeightedAverage(Map<String, dynamic> product, int oldQuantity,
    int newQuantity, num newCost) {
  if (oldQuantity > 0) requireReviewedWeightedCost(product);
  final old = product['purchasePrice'];
  final average = movingWeightedAverage(oldQuantity:oldQuantity,
      oldCost:old is num ? old : null,newQuantity:newQuantity,newCost:newCost);
  if (average == null) throw StateError('راجع تكلفة المخزون المتبقي للصنف ${product['name'] ?? ''} قبل شراء كمية جديدة.');
  return average;
}

Map<String,dynamic> weightedPurchaseFields(Map<String,dynamic> product,
    int oldQuantity,int newQuantity,num actualCost,String invoiceId) => {
  'purchasePrice':requireMovingWeightedAverage(product,oldQuantity,newQuantity,actualCost),
  'purchaseCostMethod':'weightedAverage',
  'lastPurchaseUnitCost':actualCost.toDouble(),
  'averageCostPurchaseId':invoiceId,
  'averageCostNeedsReview':false,
};

num? lastActualPurchaseCost(Map<String,dynamic> product) {
  final cost = product['lastPurchaseUnitCost'] ?? product['purchasePrice'];
  return cost is num && cost.isFinite && cost >= 0 ? cost : null;
}

/// Stock returned by a customer enters at the cost snapshotted with the sale.
/// A missing old cost must be reviewed rather than silently replaced.
Map<String,dynamic> weightedSaleReturnFields(Map<String,dynamic> product,
    int available,int quantity,Object? savedCost) {
  if (weightedCostNeedsReview(product) || savedCost is! num) return {'averageCostNeedsReview':true};
  final old=product['purchasePrice'];
  final cost=movingWeightedAverage(oldQuantity:available,oldCost:old is num?old:null,
      newQuantity:quantity,newCost:savedCost);
  return cost==null ? {'averageCostNeedsReview':true} : {'purchasePrice':cost};
}
double? weightedReturnedUnitCost(Iterable<Map<String,dynamic>> items) {
  double total=0;
  int units=0;
  for (final row in items) {
    final n=row['quantity'],p=row['purchasePriceAtSale'];
    if(n is! num || !n.isFinite || n<=0 || n!=n.toInt() || p is! num || !p.isFinite || p<0) return null;
    total+=n*p;
    units+=n.toInt();
  }
  return units>0 && total.isFinite ? total/units : null;
}


num? validRecordedCost(Object? cost) =>
    cost is num && cost.isFinite && cost >= 0 ? cost : null;

/// Preserve recorded cost for units already sold. Extra units use live cost.
/// Unknown historical cost remains unknown.
double? editedSaleUnitCost({required int oldQuantity,required num? oldCost,
    required int newQuantity,required num? currentCost}) {
  if(newQuantity<=0 || oldQuantity<0) return null;
  if(oldQuantity==0) return validRecordedCost(currentCost)?.toDouble();
  if(validRecordedCost(oldCost)==null) return null;
  if(newQuantity<=oldQuantity) return oldCost!.toDouble();
  return movingWeightedAverage(oldQuantity:oldQuantity,oldCost:oldCost,
      newQuantity:newQuantity-oldQuantity,newCost:currentCost);
}

/// Reverse actual purchase value; never silently create a negative stock value.
Map<String,dynamic> weightedPurchaseReturnFields(Map<String,dynamic> product,
    int available,int quantity,Object? actualUnitCost) {
  if(!usesMovingAverage(product)) return {};
  if(quantity<=0 || available<quantity) return {'averageCostNeedsReview':true};
  if(available==quantity) return {}; // Next receipt establishes a fresh cost.
  final prior=validRecordedCost(product['purchasePrice']);
  final removed=validRecordedCost(actualUnitCost);
  if(weightedCostNeedsReview(product) || prior==null || removed==null) {
    return {'averageCostNeedsReview':true};
  }
  final remainingValue=available*prior-quantity*removed;
  final next=remainingValue/(available-quantity);
  if(!next.isFinite || next < -0.0000001) return {'averageCostNeedsReview':true};
  return {'purchasePrice':next<0 ? 0.0 : next};
}
double? weightedPurchaseReturnUnitCost(Iterable<Map<String,dynamic>> items) =>
    weightedReturnedUnitCost(items.map((row)=>{...row,'purchasePriceAtSale':row['unitCost']}));

bool hasPostedPartialReturn(Map<String,dynamic> invoice) {
  final total=invoice['partialReturnTotal'], quantities=invoice['partialReturnQuantities'];
  return (total is num && total>0) || (quantities is Map && quantities.isNotEmpty);
}
