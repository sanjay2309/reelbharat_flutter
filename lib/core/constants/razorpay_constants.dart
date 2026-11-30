import '../api/api_constants.dart';

/// Razorpay Key ID (merchant key) — must be `rzp_test_...` or `rzp_live_...` from dashboard.
/// Prefer [RazorpayOrderSession.keyId] from backend create-order when available.
class RazorpayConstants {
  RazorpayConstants._();

  /// Fallback only — normally empty: `/plans/create-order` returns the key id
  /// for the mode (test/live) the backend is configured for.
  static const String keyId = '';
  static const String currency = 'INR';
  static const String merchantName = 'ReelBharat';

  /// Logo shown in the Razorpay checkout header. Must be a publicly reachable
  /// https URL — Razorpay fetches it server-side, so a private host renders
  /// nothing. Served by the backend at /public/logo-mark.png.
  static String get logoUrl => '${ApiConstants.uploadsBaseUrl}/logo-mark.png';

  static bool isValidKeyId(String? key) {
    final k = (key ?? '').trim();
    return k.startsWith('rzp_test_') || k.startsWith('rzp_live_');
  }

  static String resolveKeyId(String? fromBackend) {
    final b = (fromBackend ?? '').trim();
    if (isValidKeyId(b)) return b;
    final local = keyId.trim();
    if (isValidKeyId(local)) return local;
    return b.isNotEmpty ? b : local;
  }
}
