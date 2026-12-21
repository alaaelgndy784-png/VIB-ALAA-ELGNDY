// Read only the cost snapshot saved with the sold item. Do not consult
// today's catalog or reconstruct an earlier invoice from later purchases.
int? recordedProfitLineCostCents(Object? quantity, Object? savedUnitCost) {
  if (quantity is! num || !quantity.isFinite || quantity < 0 ||
      savedUnitCost is! num || !savedUnitCost.isFinite || savedUnitCost < 0) {
    return null;
  }
  final cents = quantity * savedUnitCost * 100;
  return cents.isFinite ? cents.round() : null;
}
