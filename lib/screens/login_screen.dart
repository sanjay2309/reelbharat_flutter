import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../providers/auth_provider.dart';
import 'intro_screen.dart';
import 'register_screen.dart';
import 'forgot_password_screen.dart';
import 'dashboard_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  bool _obscurePassword = true;
  String? _focusedField;
  bool _loginLoading = false;
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  late AnimationController _enterCtrl; // one-shot entry
  late AnimationController _rotCtrl; // illustration gentle rock
  late AnimationController _pulseCtrl; // pulsing dot

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();
    _rotCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _phoneFocusNode.addListener(() => setState(() {}));
    _passwordFocusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _rotCtrl.dispose();
    _pulseCtrl.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _phoneFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _onLogin() async {
    final phone = _phoneController.text.trim();
    final password = _passwordController.text;
    if (phone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter a valid 10-digit phone number'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter password'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _loginLoading = true);
    try {
      final auth = context.read<AuthProvider>();
      // A push token is optional for login. On iOS getToken() throws
      // 'apns-token-not-set' whenever no APNs token exists (push capability
      // missing, or the user denied the permission), so it must never block
      // authentication. Same guard as otp_verification_screen.dart.
      // On some Android devices getToken() never completes, which left the
      // Sign In button spinning forever — so it gets a deadline too.
      String token = '';
      try {
        token = (await FirebaseMessaging.instance.getToken().timeout(
                  const Duration(seconds: 8),
                ) ??
                '')
            .trim();
      } catch (e) {
        debugPrint('[login] FCM token unavailable: $e');
      }
      if (!mounted) return;
      final result = await auth.login(
        mobileNo: phone,
        password: password,
        fcmToken: token,
      );
      if (!mounted) return;
      if (result.success) {
        Get.offAll(() => const DashboardScreen());
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.message.isNotEmpty ? result.message : 'Login failed',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      debugPrint('[login] request failed: $e');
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
      if (mounted) setState(() => _loginLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: MobileLayout(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 24.w).copyWith(
                bottom: MediaQuery.of(context).viewInsets.bottom + 32.h,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 16.h),
                  // Back button: fade + slide from left (web: opacity 0, x -10 → 0)
                  Align(
                    alignment: Alignment.centerLeft, // start ma set
                    child: SizedBox(
                      width: 45.w, // ahiya fixed width aapo
                      child: FadeTransition(
                        opacity: _enterCtrl,
                        child: SlideTransition(
                          position:
                              Tween<Offset>(
                                begin: const Offset(
                                  -0.2,
                                  0,
                                ), // thodu vadhu left thi ave
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: _enterCtrl,
                                  curve: Curves.easeOut,
                                ),
                              ),
                          child: BackButtonApp(
                            onPressed: () =>
                                Get.offAll(() => const IntroScreen()),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // FadeTransition(
                  //   opacity: _enterCtrl,
                  //   child: SlideTransition(
                  //     position: Tween<Offset>(begin: const Offset(-0.05, 0), end: Offset.zero)
                  //         .animate(CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOut)),
                  //     child: BackButtonApp(onPressed: () => Get.offAll(() => const IntroScreen())),
                  //   ),
                  // ),
                  SizedBox(height: 24.h),
                  // Illustration: spring scale 0.6→1 + gentle rock rotation + pulsing dot
                  FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _enterCtrl,
                      curve: const Interval(0.05, 1.0),
                    ),
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.6, end: 1.0).animate(
                        CurvedAnimation(
                          parent: _enterCtrl,
                          curve: Curves.elasticOut,
                        ),
                      ),
                      child: Center(
                        child: SizedBox(
                          width: 128.w,
                          height: 128.w,
                          child: Stack(
                            children: [
                              // Rocking illustration
                              AnimatedBuilder(
                                animation: _rotCtrl,
                                builder: (_, __) => Transform.rotate(
                                  angle:
                                      0.087 *
                                      Tween<double>(begin: -1, end: 1)
                                          .animate(
                                            CurvedAnimation(
                                              parent: _rotCtrl,
                                              curve: Curves.easeInOut,
                                            ),
                                          )
                                          .value, // ±5 degrees
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(24.r),
                                    child: Image.asset(
                                      'assets/images/auth-illustration.jpg',
                                      width: 128.w,
                                      height: 128.w,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => Container(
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
                                          Icons.login_rounded,
                                          size: 56.sp,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Pulsing dot top-right
                              Positioned(
                                top: 0,
                                right: 0,
                                child: AnimatedBuilder(
                                  animation: _pulseCtrl,
                                  builder: (_, __) => Transform.scale(
                                    scale: Tween<double>(begin: 1.0, end: 1.3)
                                        .animate(
                                          CurvedAnimation(
                                            parent: _pulseCtrl,
                                            curve: Curves.easeInOut,
                                          ),
                                        )
                                        .value,
                                    child: Container(
                                      width: 14.w,
                                      height: 14.w,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: AppColors.primary.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 20.h),
                  // Title: fade + slide from y=20
                  FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _enterCtrl,
                      curve: const Interval(0.15, 1.0),
                    ),
                    child: SlideTransition(
                      position:
                          Tween<Offset>(
                            begin: const Offset(0, 0.08),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(
                              parent: _enterCtrl,
                              curve: Curves.easeOut,
                            ),
                          ),
                      child: Column(
                        children: [
                          Text(
                            'Welcome Back',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              fontSize: 28.sp,
                              fontWeight: FontWeight.w800,
                              color: context.themeFg,
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            'Sign in to continue browsing reels',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: context.themeMutedFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 24.h),
                  // Form: fade + slide from y=20 (delay 0.3)
                  FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _enterCtrl,
                      curve: const Interval(0.30, 1.0),
                    ),
                    child: SlideTransition(
                      position:
                          Tween<Offset>(
                            begin: const Offset(0, 0.08),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(
                              parent: _enterCtrl,
                              curve: Curves.easeOut,
                            ),
                          ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildLabel('Phone Number'),
                          SizedBox(height: 6.h),
                          _buildInput(
                            hint: 'Enter phone number',
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            maxLength: 10,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            prefix: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _iconBox(
                                  Icon(
                                    Icons.phone_outlined,
                                    size: 18.sp,
                                    color: AppColors.primary,
                                  ),
                                ),
                                SizedBox(width: 12.w),
                                Text(
                                  '+91',
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w500,
                                    color: context.themeMutedFg,
                                  ),
                                ),
                                SizedBox(width: 8.w),
                                Container(
                                  width: 1,
                                  height: 20,
                                  color: context.themeOutline,
                                ),
                                SizedBox(width: 8.w),
                              ],
                            ),
                            isFocused: _focusedField == 'phone',
                            focusNode: _phoneFocusNode,
                            onTap: () {
                              setState(() => _focusedField = 'phone');
                              _phoneFocusNode.requestFocus();
                            },
                          ),
                          SizedBox(height: 16.h),
                          _buildLabel('Password'),
                          SizedBox(height: 6.h),
                          _buildInput(
                            hint: 'Enter password',
                            obscure: _obscurePassword,
                            controller: _passwordController,
                            prefix: _iconBox(
                              Icon(
                                Icons.lock_outline,
                                size: 18.sp,
                                color: AppColors.primary,
                              ),
                            ),
                            suffix: GestureDetector(
                              onTap: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              child: Padding(
                                padding: EdgeInsets.only(left: 8.w),
                                child: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 20.sp,
                                  color: context.themeMutedFg,
                                ),
                              ),
                            ),
                            isFocused: _focusedField == 'password',
                            focusNode: _passwordFocusNode,
                            onTap: () {
                              setState(() => _focusedField = 'password');
                              _passwordFocusNode.requestFocus();
                            },
                          ),
                          SizedBox(height: 12.h),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Row(
                              //   children: [
                              //     SizedBox(
                              //       width: 20.w,
                              //       height: 20.w,
                              //       child: Checkbox(
                              //         value: false,
                              //         onChanged: (_) {},
                              //         activeColor: AppColors.primary,
                              //         shape: RoundedRectangleBorder(
                              //           borderRadius: BorderRadius.circular(4.r),
                              //         ),
                              //       ),
                              //     ),
                              //     SizedBox(width: 8.w),
                              //     Text(
                              //       'Remember me',
                              //       style: TextStyle(fontSize: 12.sp, color: context.themeMutedFg),
                              //     ),
                              //   ],
                              // ),
                              TextButton(
                                onPressed: () =>
                                    Get.to(() => const ForgotPasswordScreen()),
                                child: Text(
                                  'Forgot Password?',
                                  style: TextStyle(
                                    fontSize: 12.sp,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ), // close form Column
                    ), // close SlideTransition
                  ), // close FadeTransition (form)
                  SizedBox(height: 24.h),
                  // Bottom: Sign In + socials (delay 0.5)
                  FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _enterCtrl,
                      curve: const Interval(0.50, 1.0),
                    ),
                    child: SlideTransition(
                      position:
                          Tween<Offset>(
                            begin: const Offset(0, 0.08),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(
                              parent: _enterCtrl,
                              curve: Curves.easeOut,
                            ),
                          ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          GradientButton(
                            label: _loginLoading ? 'Signing In...' : 'Sign In',
                            onPressed: _loginLoading ? () {} : _onLogin,
                          ),
                          SizedBox(height: 20.h),
                          // Row(
                          //   children: [
                          //     Expanded(child: Divider(color: context.themeOutline)),
                          //     Padding(
                          //       padding: EdgeInsets.symmetric(horizontal: 12.w),
                          //       child: Text('or continue with', style: TextStyle(fontSize: 12.sp, color: context.themeMutedFg)),
                          //     ),
                          //     Expanded(child: Divider(color: context.themeOutline)),
                          //   ],
                          // ),
                          // SizedBox(height: 16.h),
                          // Row(
                          //   mainAxisAlignment: MainAxisAlignment.center,
                          //   children: [
                          //     _socialButton(Icons.g_mobiledata_rounded),
                          //     // SizedBox(width: 16.w),
                          //     // _socialButton(Icons.apple),
                          //     SizedBox(width: 16.w),
                          //     _socialButton(Icons.facebook_rounded),
                          //   ],
                          // ),
                          SizedBox(height: 20.h),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                "Don't have an account? ",
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: context.themeMutedFg,
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Get.offAll(() => const RegisterScreen()),
                                child: Text(
                                  'Create Account',
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 32.h),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.sp,
        fontWeight: FontWeight.w600,
        color: context.themeMutedFg,
        letterSpacing: 0.5,
      ),
    );
  }

  /// Web: rounded-2xl border-2 bg-card px-4 py-3.5, focus border-primary; icon in rounded-lg bg-primary/10
  Widget _buildInput({
    required String hint,
    Widget? prefix,
    Widget? suffix,
    bool obscure = false,
    bool isFocused = false,
    FocusNode? focusNode,
    VoidCallback? onTap,
    TextEditingController? controller,
    TextInputType? keyboardType,
    int? maxLength,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final hasFocus = focusNode?.hasFocus ?? isFocused;
    return TextFieldTapRegion(
      // The whole box counts as the field, so tapping its icons or padding
      // does not close the keyboard; only taps outside it do.
      child: GestureDetector(
      onTap: () {
        onTap?.call();
        focusNode?.requestFocus();
      },
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
        decoration: BoxDecoration(
          color: context.themeSurface,
          borderRadius: BorderRadius.circular(20.r),
          border: Border.all(
            color: hasFocus ? AppColors.primary : context.themeOutline,
            width: 1.5,
          ),
          boxShadow: hasFocus
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    blurRadius: 8,
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (prefix != null) ...[prefix, SizedBox(width: 10.w)],
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                obscureText: obscure,
                keyboardType: keyboardType,
                maxLength: maxLength,
                inputFormatters: inputFormatters,
                // The iOS number pad has no Done key to close it.
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w500,
                  color: context.themeFg,
                ),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(
                    color: context.themeMutedFg,
                    fontWeight: FontWeight.w400,
                    backgroundColor: Colors.transparent,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  isDense: true,
                  isCollapsed: true,
                  counterText: '',
                ),
                onTap: () {
                  onTap?.call();
                  focusNode?.requestFocus();
                },
              ),
            ),
            ?suffix,
          ],
        ),
      ),
    ),
    );
  }

  Widget _iconBox(Widget icon) {
    return Container(
      width: 32.w,
      height: 32.w,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8.r),
      ),
      alignment: Alignment.center,
      child: icon,
    );
  }

  Widget _socialButton(IconData icon) {
    return Material(
      color: context.themeSurface,
      borderRadius: BorderRadius.circular(16.r),
      child: InkWell(
        onTap: () {},
        borderRadius: BorderRadius.circular(16.r),
        child: Container(
          width: 56.w,
          height: 56.w,
          decoration: BoxDecoration(
            border: Border.all(color: context.themeOutline, width: 2),
            borderRadius: BorderRadius.circular(16.r),
          ),
          child: Icon(icon, size: 28.sp, color: context.themeFg),
        ),
      ),
    );
  }
}
