import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../providers/auth_provider.dart';
import 'otp_verification_screen.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _phoneController = TextEditingController();
  final _phoneFocusNode = FocusNode();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _phoneFocusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _phoneFocusNode.dispose();
    super.dispose();
  }

  Future<void> _onSendOtp() async {
    final phone = _phoneController.text.trim();
    if (phone.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid 10-digit phone number'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final auth = context.read<AuthProvider>();
      final result = await auth.sendForgotPasswordOtp(phone);
      if (!mounted) return;
      // No account for this number: say so now, rather than after the user
      // has waited for and typed in an SMS code.
      if (!result.success && result.message.toLowerCase().contains('not found')) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No account found for this number. Please sign up first.',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      Get.to(() => OTPVerificationScreen(
            phone: phone,
            fromForgotPassword: true,
          ));
    } catch (e) {
      debugPrint('[forgot-password] send OTP failed: $e');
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
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                    child: BackButtonApp(onPressed: () => Get.back()),
                  ),
                ),
                SizedBox(height: 32.h),
                Center(
                  child: Container(
                    width: 80.w,
                    height: 80.w,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(24.r),
                    ),
                    child: Icon(Icons.lock_outline, size: 40.sp, color: AppColors.primary),
                  ),
                ),
                SizedBox(height: 24.h),
                Text(
                  'Forgot Password?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28.sp,
                    fontWeight: FontWeight.w800,
                    color: context.themeFg,
                  ),
                ),
                SizedBox(height: 8.h),
                Text(
                  "Enter your phone number and we'll send you an OTP to reset your password",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
                ),
                SizedBox(height: 24.h),
                Text(
                  'Phone Number',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                    color: context.themeMutedFg,
                  ),
                ),
                SizedBox(height: 6.h),
                TextFieldTapRegion(
                  // The whole box counts as the field, so tapping its icons or padding
                  // does not close the keyboard; only taps outside it do.
                  child: GestureDetector(
                  onTap: () => _phoneFocusNode.requestFocus(),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
                    decoration: BoxDecoration(
                      color: context.themeSurface,
                      borderRadius: BorderRadius.circular(20.r),
                      border: Border.all(
                        color: _phoneFocusNode.hasFocus ? AppColors.primary : context.themeOutline,
                        width: 1.5,
                      ),
                      boxShadow: _phoneFocusNode.hasFocus ? [BoxShadow(color: AppColors.primary.withValues(alpha: 0.08), blurRadius: 8)] : null,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 32.w,
                          height: 32.w,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8.r),
                          ),
                          alignment: Alignment.center,
                          child: Icon(Icons.phone_outlined, size: 18.sp, color: AppColors.primary),
                        ),
                        SizedBox(width: 10.w),
                        Text('+91', style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w500, color: context.themeMutedFg)),
                        SizedBox(width: 8.w),
                        Container(width: 1, height: 18, color: context.themeOutline),
                        SizedBox(width: 8.w),
                        Expanded(
                          child: TextField(
                            controller: _phoneController,
                            focusNode: _phoneFocusNode,
                            keyboardType: TextInputType.phone,
                            maxLength: 10,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            // The iOS number pad has no Done key to close it.
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w500, color: context.themeFg),
                            decoration: InputDecoration(
                              hintText: 'Enter phone number',
                              hintStyle: TextStyle(color: context.themeMutedFg, backgroundColor: Colors.transparent),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              errorBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              counterText: '',
                              contentPadding: EdgeInsets.zero,
                              isDense: true,
                              isCollapsed: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ),
                SizedBox(height: 32.h),
                GradientButton(
                  label: _sending ? 'Sending...' : 'Send OTP',
                  onPressed: _sending ? () {} : _onSendOtp,
                ),
                SizedBox(height: 32.h),
              ],
            ),
          ),
      ),
    ),
    );
  }
}
