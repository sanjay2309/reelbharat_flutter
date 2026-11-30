import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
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
import 'login_screen.dart';

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, required this.phone, this.idToken});

  final String phone;

  /// Firebase ID token from the OTP step — the backend requires it to
  /// authorise the change, so a reset can't be requested from a phone number
  /// alone.
  final String? idToken;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _onSubmit() async {
    final pass = _passwordController.text.trim();
    final confirm = _confirmController.text.trim();
    if (pass.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 6 characters'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (pass != confirm) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Passwords do not match'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final auth = context.read<AuthProvider>();
      // The token from the OTP step expires after an hour; Firebase hands
      // back a fresh one for the same verified number.
      var idToken = widget.idToken;
      try {
        idToken =
            await FirebaseAuth.instance.currentUser?.getIdToken() ?? idToken;
      } catch (e) {
        debugPrint('[reset-password] ID token refresh failed: $e');
      }
      final result = await auth.resetForgotPassword(
        mobileNo: widget.phone,
        newPassword: pass,
        idToken: idToken,
      );
      if (!mounted) return;
      if (result.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message.isNotEmpty ? result.message : 'Password reset successfully'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.green,
          ),
        );
        Get.offAll(() => const LoginScreen());
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message.isNotEmpty ? result.message : 'Could not reset password'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      debugPrint('[reset-password] request failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not reach the server. Check your internet and try again.',
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maskedPhone = widget.phone.length == 10 ? '+91 ${widget.phone}' : widget.phone;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
          child: MobileLayout(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 24.w).copyWith(
                bottom: MediaQuery.of(context).viewInsets.bottom + 32.h,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 16.h),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 45.w,
                      child: BackButtonApp(
                        onPressed: () {
                          // Reached through Get.offAll, so there is nothing
                          // to pop, and iOS has no system Back to leave with.
                          if (Get.key.currentState?.canPop() ?? false) {
                            Get.back();
                          } else {
                            Get.offAll(() => const LoginScreen());
                          }
                        },
                      ),
                    ),
                  ),
                  SizedBox(height: 24.h),
                  Center(
                    child: Container(
                      width: 80.w,
                      height: 80.w,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(24.r),
                      ),
                      child: Icon(Icons.lock_reset_rounded, size: 40.sp, color: AppColors.primary),
                    ),
                  ),
                  SizedBox(height: 24.h),
                  Text(
                    'Create New Password',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(
                      fontSize: 26.sp,
                      fontWeight: FontWeight.w800,
                      color: context.themeFg,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'For $maskedPhone',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
                  ),
                  SizedBox(height: 24.h),
                  Text(
                    'New Password',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: context.themeMutedFg,
                    ),
                  ),
                  SizedBox(height: 6.h),
                  _buildInput(_passwordController, hint: 'Enter new password'),
                  SizedBox(height: 16.h),
                  Text(
                    'Confirm Password',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: context.themeMutedFg,
                    ),
                  ),
                  SizedBox(height: 6.h),
                  _buildInput(_confirmController, hint: 'Re-enter new password'),
                  SizedBox(height: 28.h),
                  GradientButton(
                    label: _loading ? 'Saving...' : 'Reset Password',
                    onPressed: _loading ? () {} : _onSubmit,
                  ),
                ],
              ),
            ),
        ),
      ),
    );
  }

  Widget _buildInput(TextEditingController controller, {required String hint}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: context.themeSurface,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: context.themeOutline, width: 1.5),
      ),
      child: TextField(
        controller: controller,
        obscureText: true,
        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w500, color: context.themeFg),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: context.themeMutedFg, backgroundColor: Colors.transparent),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          isDense: true,
          isCollapsed: true,
        ),
      ),
    );
  }
}

