import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Survives the app being killed while Firebase phone verification is in flight.
///
/// On iOS, Firebase phone auth without a usable APNs token falls back to a
/// reCAPTCHA page in an external browser. While the user is over there iOS is
/// free to terminate this app — it is memory-heavy (FFmpeg, video cache,
/// WebView) and therefore an easy target. When the browser hands control back,
/// the app relaunches cold: every GetX route is gone and `_AuthGate` rebuilds
/// to IntroScreen, so the OTP screen the user was on has vanished and the SMS
/// they just received is unusable.
///
/// Firebase's `verificationId` is only a string, so persisting it lets the
/// restored screen verify the code with `PhoneAuthProvider.credential(...)`
/// exactly as the original screen would have. Crucially, the restored screen
/// must NOT call verifyPhoneNumber again — that would start a second browser
/// round trip and loop forever.
class PendingOtpSession {
  const PendingOtpSession({
    required this.phone,
    required this.verificationId,
    required this.savedAtMs,
    this.registration,
  });

  final String phone;
  final String verificationId;
  final int savedAtMs;

  /// Signup payload, present only when the interrupted flow was registration.
  /// Null means this was a forgot-password session.
  ///
  /// SECURITY NOTE: this includes the password the user just chose, because
  /// the account cannot be created without it once the OTP is verified. It is
  /// plaintext in SharedPreferences for at most [maxAge] and is cleared as soon
  /// as registration succeeds or the session goes stale. Move this to the
  /// Keychain/Keystore (flutter_secure_storage) when there is time — see
  /// store/ios-submission-blockers.md.
  final Map<String, String>? registration;

  bool get isRegistration => registration != null;

  static const String _key = 'pending_otp_session_v2';

  /// Key used before signup was covered too; cleared so an old forgot-password
  /// session cannot resurrect after an upgrade.
  static const String _legacyKey = 'pending_forgot_password_otp';

  /// Firebase verification ids are short-lived; well past this a restore would
  /// only produce a confusing "session expired" on verify.
  static const Duration maxAge = Duration(minutes: 10);

  bool get isFresh =>
      DateTime.now().millisecondsSinceEpoch - savedAtMs < maxAge.inMilliseconds;

  static Future<void> save({
    required String phone,
    required String verificationId,
    Map<String, String>? registration,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'phone': phone,
          'verificationId': verificationId,
          'savedAtMs': DateTime.now().millisecondsSinceEpoch,
          'registration': ?registration,
        }),
      );
    } catch (_) {
      // Best effort — a failure here only costs the restore, not the flow.
    }
  }

  static Future<PendingOtpSession?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final phone = (map['phone'] ?? '').toString();
      final verificationId = (map['verificationId'] ?? '').toString();
      final savedAtMs = map['savedAtMs'];
      if (phone.isEmpty || verificationId.isEmpty || savedAtMs is! int) {
        return null;
      }
      final regRaw = map['registration'];
      Map<String, String>? registration;
      if (regRaw is Map) {
        registration = regRaw.map(
          (k, v) => MapEntry(k.toString(), (v ?? '').toString()),
        );
      }
      final session = PendingOtpSession(
        phone: phone,
        verificationId: verificationId,
        savedAtMs: savedAtMs,
        registration: registration,
      );
      if (!session.isFresh) {
        await clear();
        return null;
      }
      return session;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
      await prefs.remove(_legacyKey);
    } catch (_) {}
  }
}
