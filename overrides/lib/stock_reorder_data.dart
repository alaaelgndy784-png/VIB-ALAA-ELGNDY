// Pure, read-only stock report logic. Never write to accounting collections.
bool isCancellationReturn(Map<String, dynamic> row) =>
    row['returnType'] == 'cancellation';

bool reorderEligibleInvoice(Map<String, dynamic> row) =>
    !const ['cancelled','canceled','void','deleted','pending','rejected'].contains(row['status']);

Map<String, int> reorderNetQuantities(
    Iterable<Map<String, dynamic>> sales,
    Iterable<Map<String, dynamic>> returns) {
  final totals = <String, int>{};
  void add(Map<String, dynamic> doc, int sign) {
    if (!reorderEligibleInvoice(doc) || (sign < 0 && isCancellationReturn(doc))) return;
    final raw = doc['items'];
    final items = raw is List && raw.isNotEmpty ? raw : [doc];
    for (final row in items) {
      if (row is! Map) continue;
      final id = '${row['productId'] ?? ''}'.trim();
      final q = row['quantity'];
      if (id.isEmpty || q is! num || !q.isFinite || q <= 0 || q != q.roundToDouble()) continue;
      totals.update(id, (v) => v + sign * q.toInt(), ifAbsent: () => sign * q.toInt());
    }
  }
  for (final d in sales) { add(d, 1); }
  for (final d in returns) { add(d, -1); }
  return totals;
}

// Target coverage equals the selected analysis window; negative stock needs
// physical reconciliation, not an automatic purchase quantity.
int reorderSuggestion(int netSold, int stock) =>
    stock < 0 || netSold <= stock || netSold <= 0 ? 0 : netSold - stock;
