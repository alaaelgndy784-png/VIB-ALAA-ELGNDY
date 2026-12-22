// Catalog-only helpers. Never modify saved invoices, quantities or balances.
String normalizeCatalogSearch(Object? value) {
  const arabic = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
  return (value ?? '').toString().trim().toLowerCase().split('').map((c) {
    final i = arabic.indexOf(c);
    return i < 0 ? c : (i % 10).toString();
  }).join();
}

// Keep leading zeroes and use the normalized value only for deduplication.
List<String> catalogParseBarcodes(Object? value, {Object? primary}) {
  final parts = value is Iterable ? value : (value ?? '').toString().split(RegExp(r'[\r\n,،;]+'));
  final seen = <String>{normalizeCatalogSearch(primary)};
  final result = <String>[];
  for (final part in parts) {
    final code = (part ?? '').toString().trim();
    if (code.isNotEmpty && seen.add(normalizeCatalogSearch(code))) {
      result.add(code);
    }
  }
  return result;
}
List<String> catalogExtraBarcodes(Map<String, dynamic>? data) =>
    catalogParseBarcodes(data?['additionalBarcodes'], primary: data?['barcode']);

String catalogProductCodes(Map<String, dynamic>? data) =>
    [data?['code'], data?['sku'], data?['barcode'], ...catalogExtraBarcodes(data)]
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

int? catalogReorderLevel(Object? value) {
  final parsed = int.tryParse(normalizeCatalogSearch(value));
  return parsed != null && parsed >= 0 ? parsed : null;
}

// Product-level expiry, not batch/lot expiry. Blank means unknown.
DateTime? catalogExpiryDay(Object? value) {
  final text = normalizeCatalogSearch(value);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return null;
  final parts = text.split('-').map(int.parse).toList();
  if (parts[0] < 2000 || parts[0] > 2100) return null;
  final date = DateTime(parts[0], parts[1], parts[2]);
  return date.year == parts[0] && date.month == parts[1] && date.day == parts[2]
      ? date : null;
}

bool catalogMatchesStockFilter(String filter, num quantity,
    Map<String, dynamic> product, DateTime now) {
  final reorder = catalogReorderLevel(product['reorderLevel']);
  final expiry = catalogExpiryDay(product['expiryDate']);
  final today = DateTime(now.year, now.month, now.day);
  switch (filter) {
    case 'available': return quantity > 0;
    case 'empty': return quantity == 0;
    case 'low': return quantity > 0 && reorder != null && quantity <= reorder;
    case 'negative': return quantity < 0;
    case 'expired': return quantity > 0 && expiry != null && expiry.isBefore(today);
    case 'expiring': return quantity > 0 && expiry != null &&
        !expiry.isBefore(today) && !expiry.isAfter(DateTime(today.year,today.month,today.day+30));
    default: return true;
  }
}
