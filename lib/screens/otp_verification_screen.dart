import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../providers/auth_provider.dart';
import '../core/controllers/pending_otp_controller.dart';
import '../utils/pending_otp_session.dart';
import 'category_preferences_screen.dart';
import 'intro_screen.dart';
import 'login_screen.dart';
import 'reset_password_screen.dart';

/// Registration details held until the phone number is actually verified.
class PendingRegistration {
  const PendingRegistration({
    required this.fullName,
    required this.mobileNo,
    required this.password,
    required this.userType,
    required this.state,
    required this.city,
    this.businessName = '',
  });

  final String fullName;
  final String mobileNo;
  final String password;
  final String userType;
  final String state;
  final String city;
  final String businessName;
}

class OTPVerificationScreen extends StatefulWidget {
  const OTPVerificationScreen({
    super.key,
    required this.phone,
    this.password,
    this.fromForgotPassword = false,
    this.pendingRegistration,
    this.restoredVerificationId,
    this.onRestoredExit,
  });

  final String phone;

  /// After OTP verify, if set we auto-login and persist session (registration flow).
  final String? password;
  final bool fromForgotPassword;

  /// Set when this screen was rebuilt after the app was killed mid-verification.
  /// The Firebase verificationId is reused, so no new SMS and — critically — no
  /// second reCAPTCHA browser round trip.
  final String? restoredVerificationId;

  /// Set only when this screen is the app's first screen after an interrupted
  /// verification. There is no route beneath it, so Get.back() would do
  /// nothing — the host must be told to stop rendering it instead.
  final VoidCallback? onRestoredExit;

  /// When set, the account is created only after the OTP is verified — an
  /// unverified number must never end up with a usable account.
  final PendingRegistration? pendingRegistration;

  /// True while an instance rendered directly by the app's root gate is up.
  /// That instance has no route of its own, so a route-name check misses it
  /// and the restore logic would stack a duplicate screen on top.
  static bool _showingAsRoot = false;

  /// Whether an OTP screen is currently what the user is looking at.
  static bool get isOnScreen =>
      _showingAsRoot || Get.currentRoute.contains('OTPVerificationScreen');

  @override
  State<OTPVerificationScreen> createState() => _OTPVerificationScreenState();
}

class _OTPVerificationScreenState extends State<OTPVerificationScreen>
    with TickerProviderStateMixin {
  // Both registration and forgot-password use 6-digit Firebase OTP.
  int get _otpLength => 6;

  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;

  int _timer = 30;
  Timer? _timerSubscription;
  bool _verifyLoading = false;

  // Firebase phone auth state
  String? _verificationId;
  int? _resendToken;
  bool _firebaseSending = false; // sending OTP via Firebase
  String? _firebaseError; // error from Firebase

  /// Android reads the SMS itself (SMS Retriever API) and hands the credential
  /// to verificationCompleted — no typing needed while this is true.
  bool _autoDetecting = false;

  /// Arrived from auto-retrieval while a typed code was still being checked.
  /// Used if that typed code turns out to be wrong.
  PhoneAuthCredential? _queuedAutoCredential;

  /// Set once Firebase has accepted the code. The code is single-use, so any
  /// retry after this point (e.g. the backend call failed) must skip
  /// verification instead of submitting the same code again — which Firebase
  /// rejects as expired and left users unable to finish signing up.
  bool _verified = false;
  String? _firebaseIdToken;

  /// The user left this screen. A verification still in flight must not
  /// save the session again and bring the screen back when it answers.
  bool _left = false;

  // Post-verification step: create the account / open password reset.
  bool _showSuccess = false;
  bool _completing = false;
  String? _completeError;

  // Animation controllers
  late AnimationController _enterCtrl;
  late AnimationController _floatCtrl;
  late AnimationController _successCtrl;

  @override
  void initState() {
    super.initState();
    if (widget.onRestoredExit != null) {
      OTPVerificationScreen._showingAsRoot = true;
    }

    _controllers = List.generate(_otpLength, (_) => TextEditingController());
    _focusNodes = List.generate(_otpLength, (_) => FocusNode());

    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
    _successCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );

    for (final c in _controllers) {
      c.addListener(() => setState(() {}));
    }
    for (final f in _focusNodes) {
      f.addListener(() => setState(() {}));
    }

    final restored = widget.restoredVerificationId;
    if (restored != null && restored.isNotEmpty) {
      // Verification is already in flight from before the app was killed.
      // Re-sending here would open the browser again and loop.
      _verificationId = restored;
      WidgetsBinding.instance.addPostFrameCallback((_) => _startTimer());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendFirebaseOtp());
    }
  }

  void _startTimer() {
    _timer = 30;
    _timerSubscription?.cancel();
    _timerSubscription = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_timer > 0) {
        if (mounted) setState(() => _timer--);
      } else {
        _timerSubscription?.cancel();
      }
    });
  }

  void _showSnack(String message, {Color color = Colors.red}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: color,
      ),
    );
  }

  String get _enteredCode => _controllers.map((c) => c.text).join();

  void _fillCode(String code) {
    for (var i = 0; i < _otpLength; i++) {
      _controllers[i].text = i < code.length ? code[i] : '';
    }
  }

  void _clearCode() {
    for (final c in _controllers) {
      c.clear();
    }
    _focusNodes.first.requestFocus();
  }

  /// One box received text. More than one digit means a paste or the
  /// keyboard's "code from SMS" suggestion, so spread it across the boxes.
  void _onDigitChanged(int i, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= _otpLength) {
      // Longer than a code when the box already held a digit; the insert is
      // at the cursor (the end), so the code is the trailing digits.
      _fillCode(digits.substring(digits.length - _otpLength));
      FocusScope.of(context).unfocus();
    } else if (digits.length == 2 && value.length == 2) {
      // Typed into a box that already held a digit — keep the new one.
      _controllers[i].text = digits[1];
      if (i < _otpLength - 1) _focusNodes[i + 1].requestFocus();
    } else if (digits.length > 1) {
      for (var k = 0; k < digits.length && i + k < _otpLength; k++) {
        _controllers[i + k].text = digits[k];
      }
      final next = min(i + digits.length, _otpLength - 1);
      _focusNodes[next].requestFocus();
    } else if (digits.length == 1) {
      if (_controllers[i].text != digits) _controllers[i].text = digits;
      if (i < _otpLength - 1) _focusNodes[i + 1].requestFocus();
    } else if (i > 0) {
      _controllers[i].clear();
      _focusNodes[i - 1].requestFocus();
    }

    // All six digits in — verify without making the user find the button.
    if (_enteredCode.length == _otpLength) {
      FocusScope.of(context).unfocus();
      _onVerify();
    }
  }

  /// Sends (or resends) an OTP via Firebase Phone Auth.
  Future<void> _sendFirebaseOtp({bool resend = false}) async {
    if (!mounted) return;
    setState(() {
      _firebaseSending = true;
      _firebaseError = null;
    });
    if (resend) _clearCode();

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: '+91${widget.phone}',
        forceResendingToken: resend ? _resendToken : null,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (PhoneAuthCredential credential) {
          if (_left) return;
          // Android verified the number by itself: either it read the SMS
          // (auto-retrieval) or skipped the SMS entirely (instant
          // verification). Either way Firebase has proven the number, so sign
          // in straight away. The received code is shown in the boxes so what
          // the user sees matches what was verified.
          if (!mounted || _verified) return;
          final code = credential.smsCode;
          if (code != null && code.length == _otpLength) _fillCode(code);
          setState(() {
            _firebaseSending = false;
            _autoDetecting = false;
          });
          if (_verifyLoading) {
            _queuedAutoCredential = credential;
            return;
          }
          _signInWith(credential, smsCode: code);
        },
        verificationFailed: (FirebaseAuthException e) {
          if (!mounted) return;
          setState(() {
            _firebaseSending = false;
            _autoDetecting = false;
            _firebaseError = _firebaseErrorMessage(e);
            _timer = 0; // allow an immediate retry
          });
        },
        codeSent: (String verificationId, int? resendToken) async {
          if (_left) return;
          // Persist BEFORE anything else: this is what lets the OTP screen come
          // back if it was torn down during the reCAPTCHA round trip.
          final reg = widget.pendingRegistration;
          await PendingOtpSession.save(
            phone: widget.phone,
            verificationId: verificationId,
            registration: reg == null
                ? null
                : {
                    'fullName': reg.fullName,
                    'mobileNo': reg.mobileNo,
                    'password': reg.password,
                    'userType': reg.userType,
                    'state': reg.state,
                    'city': reg.city,
                    'businessName': reg.businessName,
                  },
          );

          // Firebase's reCAPTCHA runs in an in-app browser, so the app may
          // never report AppLifecycleState.resumed when it closes — the resume
          // handler cannot be relied on here. codeSent always fires in the live
          // isolate at exactly the moment verification finishes, so if this
          // screen is gone by then, bring it back from here.
          if (!mounted) {
            await PendingOtpController.restoreNow();
            return;
          }
          if (!OTPVerificationScreen.isOnScreen) {
            await PendingOtpController.restoreNow();
          }
          if (!mounted) return;

          setState(() {
            _verificationId = verificationId;
            _resendToken = resendToken;
            _firebaseSending = false;
            _autoDetecting =
                !_verified && defaultTargetPlatform == TargetPlatform.android;
          });
          _startTimer();
          // Only the copy on top takes the keyboard; a covered one would pull
          // focus away from the screen the user is looking at.
          if (_enteredCode.isEmpty && (ModalRoute.of(context)?.isCurrent ?? true)) {
            _focusNodes.first.requestFocus();
          }
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          if (!mounted) return;
          setState(() {
            _verificationId = verificationId;
            _autoDetecting = false;
          });
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _firebaseSending = false;
          _autoDetecting = false;
          _firebaseError =
              'Could not send OTP. Check your number and try again.';
          _timer = 0;
        });
      }
    }
  }

  String _firebaseErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-verification-code':
        return 'Incorrect OTP. Please check the code and try again.';
      case 'session-expired':
      case 'code-expired':
      case 'invalid-verification-id':
        return 'This OTP has expired. Tap "Resend Code" to get a new one.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a few minutes and try again.';
      case 'quota-exceeded':
        return 'OTP limit reached for now. Please try again later.';
      case 'network-request-failed':
        return 'No internet connection. Check your network and try again.';
      case 'invalid-phone-number':
        return 'This phone number is not valid.';
      default:
        return e.message ?? 'Verification failed. Please try again.';
    }
  }

  @override
  void dispose() {
    if (widget.onRestoredExit != null) {
      OTPVerificationScreen._showingAsRoot = false;
    }
    _timerSubscription?.cancel();
    _enterCtrl.dispose();
    _floatCtrl.dispose();
    _successCtrl.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _onVerify() async {
    if (_verifyLoading || _completing) return;

    // Already verified — only the backend step is left (it failed earlier or
    // the result dialog was closed). Never resubmit the used code.
    if (_verified) {
      await _completeVerifiedFlow();
      return;
    }

    final otp = _enteredCode;
    if (otp.length != _otpLength) {
      _showSnack('Please enter the $_otpLength-digit code.', color: Colors.orange);
      return;
    }
    if (_verificationId == null) {
      _showSnack(
        'OTP not sent yet. Please wait or resend.',
        color: Colors.orange,
      );
      return;
    }

    await _signInWith(
      PhoneAuthProvider.credential(
        verificationId: _verificationId!,
        smsCode: otp,
      ),
      smsCode: otp,
    );
  }

  /// Verifies the number with Firebase, then moves on to the backend step.
  Future<void> _signInWith(
    PhoneAuthCredential credential, {
    String? smsCode,
  }) async {
    if (_verified || _verifyLoading) return;
    setState(() => _verifyLoading = true);
    var ok = false;
    try {
      final cred = await FirebaseAuth.instance.signInWithCredential(credential);
      // Kept for the backend: it refuses to create an account / reset a
      // password without proof that this number was verified.
      _firebaseIdToken = await cred.user?.getIdToken();
      ok = true;
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      final queued = _queuedAutoCredential;
      _queuedAutoCredential = null;
      if (queued != null && !identical(queued, credential)) {
        // The typed code was wrong but Android has since read the real one.
        setState(() => _verifyLoading = false);
        await _signInWith(queued, smsCode: queued.smsCode);
        return;
      }
      if (e.code == 'session-expired' ||
          e.code == 'code-expired' ||
          e.code == 'invalid-verification-id') {
        setState(() => _timer = 0);
      }
      if (e.code == 'invalid-verification-code') _clearCode();
      _showSnack(_firebaseErrorMessage(e));
    } catch (e) {
      debugPrint('[OTP] verify failed: $e');
      _showSnack('Could not verify OTP. Please try again.');
    } finally {
      if (mounted) setState(() => _verifyLoading = false);
    }
    if (!ok || !mounted) return;

    _verified = true;
    _autoDetecting = false;
    _timerSubscription?.cancel();
    // Verified — the pending session must not resurrect this screen later
    // (and the stored password goes with it).
    await PendingOtpSession.clear();
    if (!mounted) return;
    await _completeVerifiedFlow(smsCode: smsCode);
  }

  /// A current ID token for the verified number. Firebase refreshes it if the
  /// cached one has expired (e.g. the user retried much later).
  Future<String?> _currentIdToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        final t = await user.getIdToken();
        if (t != null && t.isNotEmpty) _firebaseIdToken = t;
      } catch (e) {
        debugPrint('[OTP] ID token refresh failed: $e');
      }
    }
    return _firebaseIdToken;
  }

  /// FCM token for the register/login calls. Optional: on iOS without an APNs
  /// token getToken() throws, and on some Android devices it never returns,
  /// so it must not be able to block account creation.
  Future<String> _pushToken() async {
    var token = '';
    try {
      token = (await FirebaseMessaging.instance.getToken().timeout(
                const Duration(seconds: 8),
              ) ??
              '')
          .trim();
    } catch (e) {
      debugPrint('[OTP] FCM token unavailable: $e');
    }
    if (token.isEmpty) {
      token =
          'fcm_${List.generate(24, (_) => Random().nextInt(36).toRadixString(36)).join()}';
    }
    return token;
  }

  Future<void> _completeVerifiedFlow({String? smsCode}) async {
    if (_completing) return;
    setState(() {
      _completing = true;
      _completeError = null;
      _showSuccess = true;
    });
    _successCtrl.forward(from: _successCtrl.value);
    try {
      if (widget.fromForgotPassword) {
        await _completeForgotPassword(smsCode: smsCode);
      } else {
        await _completeRegistration();
      }
    } catch (e) {
      debugPrint('[OTP] completion failed: $e');
      _fail('Could not reach the server. Check your internet and tap Try Again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _completing = false;
      _completeError = message;
    });
  }

  Future<void> _completeForgotPassword({String? smsCode}) async {
    final idToken = await _currentIdToken();
    if (!mounted) return;
    final code = smsCode ?? _enteredCode;
    final verified = await context.read<AuthProvider>().verifyForgotPasswordOtp(
      mobileNo: widget.phone,
      // The backend trusts the Firebase ID token. The code is only a legacy
      // field, and instant verification on Android never produces one.
      otp: code.length == _otpLength ? code : '000000',
      idToken: idToken,
    );
    if (!mounted) return;
    if (!verified.success) {
      _fail(
        verified.message.isNotEmpty
            ? verified.message
            : 'Could not verify OTP. Please try again.',
      );
      return;
    }
    // The reset screen needs the same token to authorise the change.
    Get.offAll(
      () => ResetPasswordScreen(phone: widget.phone, idToken: idToken),
    );
  }

  Future<void> _completeRegistration() async {
    final auth = context.read<AuthProvider>();
    final fcmToken = await _pushToken();
    if (!mounted) return;

    final pending = widget.pendingRegistration;
    final password = (widget.password ?? '').isNotEmpty
        ? widget.password!
        : (pending?.password ?? '');

    // The number is verified now, so the account can be created.
    if (pending != null) {
      final idToken = await _currentIdToken();
      if (!mounted) return;
      final created = await auth.register(
        fullName: pending.fullName,
        mobileNo: pending.mobileNo,
        password: pending.password,
        userType: pending.userType,
        state: pending.state,
        city: pending.city,
        businessName: pending.businessName,
        fcmToken: fcmToken,
        idToken: idToken,
      );
      if (!mounted) return;
      if (!created.success) {
        // An earlier attempt may have created the account and only lost the
        // response (timeout, app backgrounded). Signing in with the same
        // details recovers that instead of failing on "already registered".
        final existing = await auth.login(
          mobileNo: pending.mobileNo,
          password: pending.password,
          fcmToken: fcmToken,
        );
        if (!mounted) return;
        if (existing.success) {
          Get.offAll(() => const CategoryPreferencesScreen());
          return;
        }
        _fail(
          created.message.isNotEmpty
              ? created.message
              : 'Could not create your account. Please try again.',
        );
        return;
      }
    }

    if (password.isEmpty) {
      // Nothing to sign in with — the account exists, so let them log in.
      Get.offAll(() => const LoginScreen());
      return;
    }

    // Sign in so the session is persisted before onboarding continues.
    final result = await auth.login(
      mobileNo: widget.phone,
      password: password,
      fcmToken: fcmToken,
    );
    if (!mounted) return;
    if (result.success) {
      Get.offAll(() => const CategoryPreferencesScreen());
      return;
    }
    // The account was created but there is no session. Continuing to the
    // preferences screen without one is what made sign-up look broken —
    // every call there failed. Send them to log in instead.
    Get.offAll(() => const LoginScreen());
    Get.snackbar(
      'Account created',
      result.message.isNotEmpty
          ? '${result.message} Please sign in with your new password.'
          : 'Please sign in with your mobile number and password.',
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.all(12),
    );
  }

  void _onSuccessDismiss() {
    if (_completing) return;
    _successCtrl.reverse().then((_) {
      if (mounted) setState(() => _showSuccess = false);
    });
  }

  Future<void> _leave() async {
    if (_completing) return;
    _left = true;
    // The clear MUST complete before navigating. Unawaited, the restore could
    // still see the stored session and push this screen straight back —
    // which is why Back appeared dead.
    await PendingOtpSession.clear();
    final exit = widget.onRestoredExit;
    if (exit != null) {
      // Rendered as the app's first screen: there is no route beneath to pop
      // to, so hand control back to the gate.
      exit();
      return;
    }
    if (Get.key.currentState?.canPop() ?? false) {
      Get.back();
    } else {
      // Restored onto an empty stack — pop would be a no-op and strand the
      // user here.
      Get.offAll(() => const IntroScreen());
    }
  }

  // Helper: staggered fade animation by time window [begin, end] within _enterCtrl
  Animation<double> _fade(double begin, double end) => CurvedAnimation(
    parent: _enterCtrl,
    curve: Interval(begin, end, curve: Curves.easeOut),
  );

  Widget _buildSuccessDialog() {
    final dialogScale = Tween<double>(
      begin: 0.5,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _successCtrl, curve: Curves.elasticOut));
    final checkScale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _successCtrl,
        curve: const Interval(0.35, 1.0, curve: Curves.elasticOut),
      ),
    );
    final error = _completeError;

    return AnimatedBuilder(
      animation: _successCtrl,
      builder: (context, child) => Opacity(
        opacity: _successCtrl.value.clamp(0.0, 1.0),
        child: Material(
          color: context.themeFg.withValues(alpha: 0.6 * _successCtrl.value),
          child: Center(
            child: ScaleTransition(
              scale: dialogScale,
              child: Container(
                margin: EdgeInsets.symmetric(horizontal: 24.w),
                padding: EdgeInsets.all(32.w),
                decoration: BoxDecoration(
                  color: context.themeSurface,
                  borderRadius: BorderRadius.circular(28.r),
                  boxShadow: [
                    BoxShadow(
                      color: context.themeFg.withValues(alpha: 0.18),
                      blurRadius: 32,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (error != null)
                      Align(
                        alignment: Alignment.topRight,
                        child: GestureDetector(
                          onTap: _onSuccessDismiss,
                          child: Padding(
                            padding: EdgeInsets.all(4.w),
                            child: Icon(
                              Icons.close,
                              size: 20.sp,
                              color: context.themeMutedFg,
                            ),
                          ),
                        ),
                      ),
                    ScaleTransition(
                      scale: checkScale,
                      child: Container(
                        width: 80.w,
                        height: 80.w,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [AppColors.primary, AppColors.primary],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 40.sp,
                          color: AppColors.primaryForeground,
                        ),
                      ),
                    ),
                    SizedBox(height: 20.h),
                    Text(
                      error == null ? 'Phone Verified 🎉' : 'Almost there',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                        fontSize: 22.sp,
                        fontWeight: FontWeight.w800,
                        color: context.themeFg,
                      ),
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      error ??
                          (widget.fromForgotPassword
                              ? 'Taking you to reset your password…'
                              : 'Creating your account and signing you in…'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: error == null
                            ? context.themeMutedFg
                            : Colors.red.shade400,
                      ),
                    ),
                    SizedBox(height: 24.h),
                    if (error == null)
                      SizedBox(
                        width: 28.w,
                        height: 28.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 3,
                          color: AppColors.primary,
                        ),
                      )
                    else ...[
                      GradientButton(
                        label: 'Try Again',
                        onPressed: _completeVerifiedFlow,
                      ),
                      if (!widget.fromForgotPassword) ...[
                        SizedBox(height: 8.h),
                        TextButton(
                          onPressed: () =>
                              Get.offAll(() => const LoginScreen()),
                          child: Text(
                            'Already have an account? Sign In',
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // System back / swipe goes through the same path as the on-screen back
    // button. A plain pop left the pending session behind, so the OTP screen
    // popped up again on the next app resume.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: MobileLayout(
          child: Stack(
            children: [
              SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24.w, 4.h, 24.w, 32.h).copyWith(
                  bottom: MediaQuery.of(context).viewInsets.bottom + 32.h,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Back button ─────────────────────────────────────
                    Align(
                      alignment: Alignment.centerLeft, // start ma set
                      child: SizedBox(
                        width: 45.w, // ahiya fixed width aapo
                        child: FadeTransition(
                          opacity: _enterCtrl,
                          child: SlideTransition(
                            position:
                                Tween<Offset>(
                                  begin: const Offset(-0.2, 0),
                                  // thodu vadhu left thi ave
                                  end: Offset.zero,
                                ).animate(
                                  CurvedAnimation(
                                    parent: _enterCtrl,
                                    curve: Curves.easeOut,
                                  ),
                                ),
                            child: BackButtonApp(onPressed: _leave),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: 24.h),

                    // ── Illustration: spring scale 0.6→1 + float ────────
                    FadeTransition(
                      opacity: _fade(0.05, 0.65),
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.6, end: 1.0).animate(
                          CurvedAnimation(
                            parent: _enterCtrl,
                            curve: const Interval(
                              0.05,
                              0.7,
                              curve: Curves.elasticOut,
                            ),
                          ),
                        ),
                        child: Center(
                          child: AnimatedBuilder(
                            animation: _floatCtrl,
                            builder: (context, child) => Transform.translate(
                              offset: Offset(
                                0,
                                Tween<double>(begin: 0, end: -8)
                                    .animate(
                                      CurvedAnimation(
                                        parent: _floatCtrl,
                                        curve: Curves.easeInOut,
                                      ),
                                    )
                                    .value,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(24.r),
                                child: Image.asset(
                                  'assets/images/otp-illustration.jpg',
                                  width: 128.w,
                                  height: 128.w,
                                  fit: BoxFit.contain,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Container(
                                        width: 128.w,
                                        height: 128.w,
                                        decoration: BoxDecoration(
                                          color: AppColors.primary.withValues(
                                            alpha: 0.08,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            24.r,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.sms_outlined,
                                          size: 56.sp,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: 24.h),

                    // ── Title & subtitle (delay ~0.15) ──────────────────
                    FadeTransition(
                      opacity: _fade(0.18, 0.75),
                      child: SlideTransition(
                        position:
                            Tween<Offset>(
                              begin: const Offset(0, 0.12),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: _enterCtrl,
                                curve: const Interval(
                                  0.18,
                                  0.75,
                                  curve: Curves.easeOut,
                                ),
                              ),
                            ),
                        child: Column(
                          children: [
                            Text(
                              'Verify Phone',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.outfit(
                                fontSize: 30.sp,
                                fontWeight: FontWeight.w800,
                                color: context.themeFg,
                              ),
                            ),
                            SizedBox(height: 8.h),
                            RichText(
                              textAlign: TextAlign.center,
                              text: TextSpan(
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: context.themeMutedFg,
                                ),
                                children: [
                                  TextSpan(
                                    text:
                                        "We've sent a ${_otpLength}-digit code to ",
                                  ),
                                  TextSpan(
                                    text: '+91 ${widget.phone}',
                                    style: TextStyle(
                                      color: context.themeFg,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: 32.h),

                    // ── OTP boxes: staggered fade (delay 0.25 + i*0.08) ─
                  LayoutBuilder(builder: (context, constraints) {
                    final n = _controllers.length;
                    // Divide available width evenly; cap at 64 for 4-digit, smaller for 6.
                    final totalPad = 12.0 * n; // 6.w gap on each side
                    final boxSize = ((constraints.maxWidth - totalPad) / n).clamp(40.0, 64.0);
                    final boxPad = ((constraints.maxWidth - boxSize * n) / (n * 2)).clamp(4.0, 10.0);
                    return AutofillGroup(
                      child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(n, (i) {
                      final boxDelay = 0.25 + i * 0.06;
                      final boxEnd = (boxDelay + 0.3).clamp(0.0, 1.0);
                      final isFilled = _controllers[i].text.isNotEmpty;
                      final isFocused = _focusNodes[i].hasFocus;

                      return FadeTransition(
                        opacity: _fade(boxDelay, boxEnd),
                        child: SlideTransition(
                            position:
                                Tween<Offset>(
                                  begin: const Offset(0, 0.2),
                                  end: Offset.zero,
                                ).animate(
                                  CurvedAnimation(
                                    parent: _enterCtrl,
                                    curve: Interval(
                                      boxDelay,
                                      boxEnd,
                                      curve: Curves.easeOut,
                                    ),
                                  ),
                                ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: boxPad),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: boxSize,
                                height: boxSize,
                                decoration: BoxDecoration(
                                  color: context.themeSurface,
                                  borderRadius: BorderRadius.circular(20.r),
                                  border: Border.all(
                                    // web: digit ? border-primary : border-border
                                    color: isFilled
                                        ? AppColors.primary
                                        : isFocused
                                        ? AppColors.primary.withValues(
                                            alpha: 0.6,
                                          )
                                        : AppColors.border,
                                    width: 2,
                                  ),
                                  boxShadow: isFilled
                                      ? [
                                          BoxShadow(
                                            color: AppColors.primary.withValues(
                                              alpha: 0.12,
                                            ),
                                            blurRadius: 6,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Center(
                                  child: TextField(
                                    controller: _controllers[i],
                                    focusNode: _focusNodes[i],
                                    keyboardType: TextInputType.number,
                                    // No maxLength: it cut a pasted / autofilled
                                    // code down to its first digit.
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    // Lets the keyboard offer the code straight
                                    // from the SMS (iOS "From Messages", Gboard).
                                    autofillHints: i == 0
                                        ? const [AutofillHints.oneTimeCode]
                                        : null,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.outfit(
                                      fontSize: 24.sp,
                                      fontWeight: FontWeight.w700,
                                      color: context.themeFg,
                                    ),
                                    decoration: const InputDecoration(
                                      counterText: '',
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      errorBorder: InputBorder.none,
                                      disabledBorder: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                      isDense: true,
                                      isCollapsed: true,
                                    ),
                                    onChanged: (v) => _onDigitChanged(i, v),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                      ),  // end Row
                    );  // end AutofillGroup
                  }),   // end LayoutBuilder
                  SizedBox(height: 24.h),

                    // ── Firebase sending indicator ───────────────────────
                    if (_firebaseSending || _autoDetecting)
                      Padding(
                        padding: EdgeInsets.only(bottom: 8.h),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 14.w,
                              height: 14.w,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            ),
                            SizedBox(width: 8.w),
                            Text(
                              _firebaseSending
                                  ? 'Sending OTP…'
                                  : 'Detecting the OTP automatically…',
                              style: TextStyle(
                                fontSize: 13.sp,
                                color: context.themeMutedFg,
                              ),
                            ),
                          ],
                        ),
                      ),

                    // ── Firebase error ────────────────────────────────────
                    if (_firebaseError != null)
                      Padding(
                        padding: EdgeInsets.only(bottom: 8.h),
                        child: Text(
                          _firebaseError!,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13.sp, color: Colors.red),
                        ),
                      ),

                    // ── Timer / Resend (hidden while Firebase is sending) ─
                    if (!_firebaseSending && !_verified)
                    FadeTransition(
                      opacity: _fade(0.35, 0.9),
                      child: Center(
                        child: _timer > 0
                            ? RichText(
                                text: TextSpan(
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    color: context.themeMutedFg,
                                  ),
                                  children: [
                                    const TextSpan(text: 'Resend code in '),
                                    TextSpan(
                                      text: '${_timer}s',
                                      style: TextStyle(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : GestureDetector(
                                onTap: _firebaseSending
                                    ? null
                                    : () => _sendFirebaseOtp(resend: true),
                                child: Text(
                                  'Resend Code',
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                    color: _firebaseSending
                                        ? context.themeMutedFg
                                        : AppColors.primary,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    SizedBox(height: 32.h),

                    // ── Verify button (delay 0.4) ────────────────────────
                    FadeTransition(
                      opacity: _fade(0.45, 1.0),
                      child: SlideTransition(
                        position:
                            Tween<Offset>(
                              begin: const Offset(0, 0.15),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: _enterCtrl,
                                curve: const Interval(
                                  0.45,
                                  1.0,
                                  curve: Curves.easeOut,
                                ),
                              ),
                            ),
                        child: GradientButton(
                          label: _verifyLoading
                              ? 'Verifying…'
                              : _verified
                              ? 'Continue'
                              : 'Verify & Continue',
                          onPressed: _onVerify,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_showSuccess) _buildSuccessDialog(),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
