import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../screens/otp_verification_screen.dart';
import '../../utils/pending_otp_session.dart';

/// Puts the user back on the OTP screen when phone verification was interrupted.
///
/// On iOS, Firebase phone auth verifies the app through a reCAPTCHA page in a
/// Safari view. While that is up the app can be terminated by iOS, and even
/// when it survives, an unrelated `Get.offAll` (e.g. the 401 sign-out redirect)
/// can tear the OTP route off the stack. Either way the user comes back to the
/// first screen holding an SMS they cannot use.
///
/// This lives in a `permanent: true` controller rather than in a widget on
/// purpose: `Get.offAll` disposes every route, so a widget-based observer stops
/// listening exactly when it is needed most. A permanent controller survives.
class PendingOtpController extends GetxController with WidgetsBindingObserver {
  bool _restoring = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    // Cold start: the app may have been killed during the Safari round trip.
    WidgetsBinding.instance.addPostFrameCallback((_) => restoreIfPending());
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from the Safari view, or from anywhere else.
    if (state == AppLifecycleState.resumed) {
      restoreIfPending();
    }
  }

  /// Restore from anywhere, without needing a reference to the controller.
  /// Used by the codeSent callback, which is the only reliable signal that
  /// Firebase verification finished when the reCAPTCHA ran in an in-app Safari
  /// view (no AppLifecycleState.resumed is emitted in that case).
  static Future<void> restoreNow() async {
    if (!Get.isRegistered<PendingOtpController>()) return;
    await Get.find<PendingOtpController>().restoreIfPending(immediate: true);
  }

  Future<void> restoreIfPending({bool immediate = false}) async {
    if (_restoring) return;
    _restoring = true;
    try {
      final pending = await PendingOtpSession.load();
      if (pending == null) return;

      // Already showing it — the app survived the round trip intact.
      if (OTPVerificationScreen.isOnScreen) return;

      // Let whatever navigation is already in flight settle first, otherwise a
      // late Get.offAll can land on top of the screen we just restored. When
      // called straight from codeSent the screen should appear at once, so the
      // settle delay is skipped.
      await Future<void>.delayed(
        Duration(milliseconds: immediate ? 60 : 400),
      );
      if (OTPVerificationScreen.isOnScreen) return;
      if (await PendingOtpSession.load() == null) return;

      final reg = pending.registration;
      if (reg != null) {
        Get.to(
          () => OTPVerificationScreen(
            phone: pending.phone,
            password: reg['password'],
            restoredVerificationId: pending.verificationId,
            pendingRegistration: PendingRegistration(
              fullName: reg['fullName'] ?? '',
              mobileNo: reg['mobileNo'] ?? pending.phone,
              password: reg['password'] ?? '',
              userType: reg['userType'] ?? 'individual',
              state: reg['state'] ?? '',
              city: reg['city'] ?? '',
              businessName: reg['businessName'] ?? '',
            ),
          ),
        );
        return;
      }

      Get.to(
        () => OTPVerificationScreen(
          phone: pending.phone,
          fromForgotPassword: true,
          restoredVerificationId: pending.verificationId,
        ),
      );
    } finally {
      _restoring = false;
    }
  }
}
