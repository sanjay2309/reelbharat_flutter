import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import '../core/theme/app_colors.dart';
import 'onboarding_screen.dart';
import 'login_screen.dart';

class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with TickerProviderStateMixin {
  // Logo: enter with spring scale 0.5 → 1, opacity 0 → 1
  late AnimationController _logoEnterCtrl;
  // Logo floating up/down (0 → -8 → 0), 3s repeat
  late AnimationController _logoFloatCtrl;
  // Content: fade + slide from y=30 → 0, delay 0.3s
  late AnimationController _contentCtrl;
  // Orb 1: x [0,30,0] y [0,-20,0], 8s
  late AnimationController _orb1Ctrl;
  // Orb 2: x [0,-20,0] y [0,30,0], 10s
  late AnimationController _orb2Ctrl;
  // Particles: each has own phase from one 4s controller
  late AnimationController _particleCtrl;
  // Shimmer sweep on button, 2s repeat
  late AnimationController _shimmerCtrl;

  @override
  void initState() {
    super.initState();

    _logoEnterCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))
      ..forward();

    _logoFloatCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 3))
      ..repeat(reverse: true);

    _contentCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _contentCtrl.forward();
    });

    _orb1Ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 8))
      ..repeat(reverse: true);

    _orb2Ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 10))
      ..repeat(reverse: true);

    _particleCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 4))
      ..repeat();

    _shimmerCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))
      ..repeat();
  }

  @override
  void dispose() {
    _logoEnterCtrl.dispose();
    _logoFloatCtrl.dispose();
    _contentCtrl.dispose();
    _orb1Ctrl.dispose();
    _orb2Ctrl.dispose();
    _particleCtrl.dispose();
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // ── Layer 1: Real background city photo (splash-bg.jpg) ──
          Positioned.fill(
            child: Image.asset(
              'assets/images/splash-bg.jpg',
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (_, __, ___) => Container(color: const Color(0xFF1A1A2E)),
            ),
          ),

          // ── Layer 2: Dark gradient overlay (web: from-foreground/30 via/50 to/95) ──
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.45, 1.0],
                  colors: [
                    Colors.black.withValues(alpha: 0.30),
                    Colors.black.withValues(alpha: 0.55),
                    Colors.black.withValues(alpha: 0.96),
                  ],
                ),
              ),
            ),
          ),

          // ── Layer 3: Animated orb 1 (top-right, primary/20, blur) ──
          AnimatedBuilder(
            animation: _orb1Ctrl,
            builder: (_, __) => Positioned(
              top: 96.h,
              right: 32.w,
              child: Transform.translate(
                offset: Offset(30 * _orb1Ctrl.value, -20 * _orb1Ctrl.value),
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                  child: Container(
                    width: 128.w,
                    height: 128.w,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primary.withValues(alpha: 0.20),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── Layer 4: Animated orb 2 (bottom-left, primary/15, blur) ──
          AnimatedBuilder(
            animation: _orb2Ctrl,
            builder: (_, __) => Positioned(
              bottom: 160.h,
              left: 16.w,
              child: Transform.translate(
                offset: Offset(-20 * _orb2Ctrl.value, 30 * _orb2Ctrl.value),
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                  child: Container(
                    width: 160.w,
                    height: 160.w,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primary.withValues(alpha: 0.15),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── Layer 5: Floating particles (6 dots, primary/40) ──
          ...List.generate(6, (i) {
            return AnimatedBuilder(
              animation: _particleCtrl,
              builder: (_, __) {
                final t = (_particleCtrl.value + i * 0.15) % 1.0;
                final pulse = t < 0.5 ? t * 2.0 : 2.0 - t * 2.0;
                final yOffset = -30.0 * pulse;
                final opacity = 0.3 + 0.5 * pulse;
                final scale = 1.0 + 0.5 * pulse;
                return Positioned(
                  left: (15 + i * 15).toDouble() * MediaQuery.of(context).size.width / 100,
                  top: (20 + (i % 3) * 25).toDouble() * MediaQuery.of(context).size.height / 100 + yOffset,
                  child: Opacity(
                    opacity: opacity.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: scale,
                      child: Container(
                        width: 8.w,
                        height: 8.w,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.40),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          }),

          // ── Layer 6: All content (SafeArea) ──
          SafeArea(
            child: Column(
              children: [
                SizedBox(height: 48.h),

                // Logo section: spring scale+fade entry, then floating y animation
                AnimatedBuilder(
                  animation: _logoEnterCtrl,
                  builder: (_, child) {
                    final scale = Tween<double>(begin: 0.5, end: 1.0).animate(
                      CurvedAnimation(parent: _logoEnterCtrl, curve: Curves.elasticOut),
                    );
                    return FadeTransition(
                      opacity: _logoEnterCtrl,
                      child: ScaleTransition(scale: scale, child: child),
                    );
                  },
                  child: AnimatedBuilder(
                    animation: _logoFloatCtrl,
                    builder: (_, __) {
                      final floatY = Tween<double>(begin: 0, end: -8).animate(
                        CurvedAnimation(parent: _logoFloatCtrl, curve: Curves.easeInOut),
                      );
                      return Transform.translate(
                        offset: Offset(0, floatY.value),
                        child: Column(
                          children: [
                            // App logo (transparent mark — same asset as the
                            // reel watermark, so branding stays in one place).
                            Image.asset(
                              'assets/images/logo_mark.png',
                              width: 96.w,
                              height: 96.w,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.medium,
                            ),
                            SizedBox(height: 16.h),
                            // ReelBharat title (web: text-3xl font-bold text-primary-foreground)
                            Text(
                              'Reel Bharat',
                              style: TextStyle(
                                fontSize: 30.sp,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryForeground,
                                letterSpacing: -0.5,
                              ),
                            ),
                            SizedBox(height: 4.h),
                            // Made in India (web: text-xs tracking-[0.3em] uppercase text-primary-foreground/60)
                            Text(
                              'Made in India 🇮🇳',
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w500,
                                color: AppColors.primaryForeground.withValues(alpha: 0.60),
                                letterSpacing: 3.0,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                const Spacer(),

                // Main content: opacity 0→1 + y 30→0, delay 0.3s (web: motion initial/animate)
                AnimatedBuilder(
                  animation: _contentCtrl,
                  builder: (_, child) {
                    return FadeTransition(
                      opacity: _contentCtrl,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.12),
                          end: Offset.zero,
                        ).animate(CurvedAnimation(
                          parent: _contentCtrl,
                          curve: Curves.easeOut,
                        )),
                        child: child,
                      ),
                    );
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 32.w),
                    child: Column(
                      children: [
                        // "India's Own Reel Market" (web: text-4xl bold, "Reel Market" in orange gradient)
                        RichText(
                          textAlign: TextAlign.center,
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: 36.sp,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              color: AppColors.primaryForeground,
                              fontFamily: 'Poppins',
                            ),
                            children: [
                              const TextSpan(text: "India's Own "),
                              WidgetSpan(
                                alignment: PlaceholderAlignment.baseline,
                                baseline: TextBaseline.alphabetic,
                                child: ShaderMask(
                                  shaderCallback: (bounds) => const LinearGradient(
                                    colors: [
                                      AppColors.primaryGradientStart,
                                      AppColors.primary,
                                    ],
                                  ).createShader(bounds),
                                  blendMode: BlendMode.srcIn,
                                  child: Text(
                                    'Reel Market',
                                    style: TextStyle(
                                      fontSize: 36.sp,
                                      fontWeight: FontWeight.w800,
                                      height: 1.25,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 12.h),
                        // Description (web: text-sm text-primary-foreground/70)
                        Text(
                          'Buy & sell through engaging video reels. Create stunning.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14.sp,
                            color: AppColors.primaryForeground.withValues(alpha: 0.70),
                            height: 1.55,
                          ),
                        ),
                        SizedBox(height: 28.h),

                        // ── Get Started Free (web: gradient-primary rounded-2xl + shimmer sweep) ──
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(20.r),
                                child: InkWell(
                                  onTap: () => Get.offAll(() => const OnboardingScreen()),
                                  borderRadius: BorderRadius.circular(20.r),
                                  child: Ink(
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        begin: Alignment.centerLeft,
                                        end: Alignment.centerRight,
                                        colors: [
                                          AppColors.primaryGradientStart,
                                          AppColors.primary,
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(20.r),
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.primary.withValues(alpha: 0.40),
                                          blurRadius: 20,
                                          offset: const Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(vertical: 16.h),
                                      child: Center(
                                        child: Text(
                                          'Get Started Free',
                                          style: TextStyle(
                                            fontSize: 16.sp,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.primaryForeground,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Shimmer sweep overlay (web: bg-primary-foreground/10 x "-100%" → "200%")
                            Positioned.fill(
                              child: IgnorePointer(
                                child: AnimatedBuilder(
                                  animation: _shimmerCtrl,
                                  builder: (_, __) {
                                    return ClipRRect(
                                      borderRadius: BorderRadius.circular(20.r),
                                      child: Align(
                                        alignment: Alignment(
                                          -1.5 + 3.0 * _shimmerCtrl.value,
                                          0,
                                        ),
                                        child: Container(
                                          width: 80.w,
                                          decoration: BoxDecoration(
                                            color: AppColors.primaryForeground.withValues(alpha: 0.10),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),

                        SizedBox(height: 12.h),

                        // ── I already have an account (web: bg-primary-foreground/10 backdrop-blur border) ──
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20.r),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                            child: GestureDetector(
                              onTap: () => Get.offAll(() => const LoginScreen()),
                              child: Container(
                                width: double.infinity,
                                padding: EdgeInsets.symmetric(vertical: 16.h),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryForeground.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(20.r),
                                  border: Border.all(
                                    color: AppColors.primaryForeground.withValues(alpha: 0.15),
                                    width: 1,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    'I already have an account',
                                    style: TextStyle(
                                      fontSize: 16.sp,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primaryForeground,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 40.h),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
