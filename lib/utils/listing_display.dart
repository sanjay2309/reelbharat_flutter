/// Rules for when listing location / price should appear in UI (empty, em dash, 0, etc. → hide).

/// `true` when [raw] should be shown as listing location text.
bool hasListingLocationText(String? raw) {
  final t = (raw ?? '').trim();
  if (t.isEmpty) return false;
  switch (t) {
    case '—':
    case '-':
    case '–':
      return false;
  }
  final l = t.toLowerCase();
  if (l == 'n/a' || l == 'na' || l == 'null' || l == 'none') return false;
  return true;
}

/// `true` when [s] is non-empty price text worth showing (handles placeholders and zero).
bool hasListingPriceText(String? s) {
  final t = (s ?? '').trim();
  if (t.isEmpty) return false;
  switch (t) {
    case '—':
    case '-':
    case '–':
      return false;
  }
  final l = t.toLowerCase();
  if (l == 'n/a' || l == 'na') return false;
  if (t == '0' || t == '₹0' || t == '₹0.0' || t == '₹0.00') return false;
  if (t == '₹') return false;
  return true;
}

/// Format API numeric [price] for cards / feed; empty string when missing or non-positive.
String formatReelPriceForDisplay(String? priceStr) {
  if (priceStr == null || priceStr.trim().isEmpty) return '';
  final s = priceStr.trim();
  final n = int.tryParse(s);
  if (n == null) {
    return hasListingPriceText(s) ? s : '';
  }
  if (n <= 0) return '';
  if (n >= 10000000) {
    return '₹${(n / 10000000).toStringAsFixed(1).replaceAll('.0', '')} Cr';
  }
  if (n >= 100000) {
    return '₹${(n / 100000).toStringAsFixed(1).replaceAll('.0', '')} Lakh';
  }
  if (n >= 1000) {
    return '₹${(n / 1000).toStringAsFixed(1).replaceAll('.0', '')}K';
  }
  return '₹$n';
}
