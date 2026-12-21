// Catalog-only helpers. Never modify saved invoices, quantities or balances.
String normalizeCatalogSearch(Object? value) {
  const arabic = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
  return (value ?? '').toString().trim().toLowerCase().split('').map((c) {
    final i = arabic.indexOf(c);
    return i < 0 ? c : (i % 10).toString();
  }).join();
}

String catalogProductCodes(Map<String, dynamic>? data) =>
    [data?['code'], data?['sku'], data?['barcode']]
        .where((v) => v != null).join(' ');

bool catalogProductMatches(String name, String id, String codes, String query) {
  final haystack = normalizeCatalogSearch('$name $id $codes');
  return normalizeCatalogSearch(query).split(RegExp(r'\s+'))
      .every((word) => haystack.contains(word));
}

double? catalogPriceValue(Object? value) {
  final parsed = value is num ? value.toDouble()
      : double.tryParse(normalizeCatalogSearch(value).replaceAll(',', '.').replaceAll('٫', '.'));
  return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
}

List<double?> catalogPriceLevels(Map<String, dynamic> data) =>
    [catalogPriceValue(data['price']), catalogPriceValue(data['price2']),
     catalogPriceValue(data['price3'])];

bool catalogTierIsUsable(double? price, num? cost) =>
    price != null && price.isFinite && price >= 0 &&
    cost != null && cost.isFinite && cost >= 0 && price >= cost;

double? catalogWeightedCost({required int oldQuantity, required num? oldCost,
    required int newQuantity, required num? newCost}) {
  if (oldQuantity < 0 || newQuantity <= 0 || newCost == null ||
      !newCost.isFinite || newCost < 0) return null;
  if (oldQuantity == 0) return newCost.toDouble();
  if (oldCost == null || !oldCost.isFinite || oldCost < 0) return null;
  final average = (oldQuantity * oldCost + newQuantity * newCost) /
      (oldQuantity + newQuantity);
  return average.isFinite ? average : null;
}
