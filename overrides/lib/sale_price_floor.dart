/// Protects invoice persistence from below-cost sales. The unit price must be
/// the *final* per-unit amount after discounts, not the catalog/base price.
/// A missing cost cannot prove that a sale is safe, so it blocks the sale.
String? belowCostSaleMessage({
  required String productName,
  required double unitPrice,
  required num? unitCost,
}) {
  final name = productName.trim().isEmpty ? 'غير معروف' : productName.trim();
  if (!unitPrice.isFinite || unitPrice < 0) {
    return 'سعر بيع الصنف "$name" غير صحيح';
  }
  if (unitCost == null || !unitCost.isFinite || unitCost < 0) {
    return 'لا يمكن بيع "$name": سعر التكلفة غير مسجل أو غير صحيح. سجل التكلفة أولاً.';
  }
  final cost = unitCost.toDouble();
  if (unitPrice + 0.0000001 < cost) {
    return 'ممنوع بيع "$name" بسعر ${unitPrice.toStringAsFixed(2)} ج.م؛ سعر التكلفة ${cost.toStringAsFixed(2)} ج.م.';
  }
  return null;
}


/// Suggest a customer's previous net price only if the available product
/// history does not indicate a subsequent catalog price increase.
/// Old documents do not have a dedicated price-change timestamp: a more
/// recent product edit is treated conservatively when the catalog is higher.
double customerRepeatSalePrice({
  required double catalogPrice,
  required num? currentCost,
  required double? lastPrice,
  required double? lastBasePrice,
  required bool productEditedSinceSale,
  required bool canEditPrice,
}) {
  if (!catalogPrice.isFinite || catalogPrice < 0) return catalogPrice;
  final cost = currentCost?.toDouble();
  double suggested = catalogPrice;
  if (lastPrice != null && lastPrice.isFinite && lastPrice >= 0) {
    final old = (lastPrice * 100).round() / 100;
    final priorBase = lastBasePrice != null && lastBasePrice.isFinite
        && lastBasePrice >= old ? lastBasePrice : old;
    final increased = productEditedSinceSale && catalogPrice > priorBase + 0.0000001;
    if (!increased && (cost == null || old >= cost) &&
        (canEditPrice || old <= catalogPrice)) {
      suggested = old;
    }
  }
  // A locked employee cannot enter an above-catalog amount. The existing
  // live-cost validation blocks saving if the catalog itself is below cost.
  if (canEditPrice && cost != null && cost.isFinite && cost >= 0 && suggested < cost) {
    suggested = (cost * 100).ceil() / 100;
  }
  return suggested;
}
