import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/gradient_button.dart';
import '../models/onboarding_item.dart';
import '../providers/onboarding_provider.dart';
import 'login_screen.dart';
import 'register_screen.dart';

/// Fallback slide when API returns empty
OnboardingItem get _fallbackSlide => OnboardingItem(
  id: '0',
  onboardingImage: '',
  onboardingTitle: 'Sell with Reels',
  onboardingDesc:
      'Create short video ads for your products. Reach millions of buyers across India instantly.',
);

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  int _current = 0;
  late AnimationController _blobController;
  late AnimationController _circle1Controller;
  late AnimationController _circle2Controller;

  @override
  void initState() {
    super.initState();
    _blobController = AnimationController(
      duration: const Duration(seconds: 8),
      vsync: this,
    )..repeat(reverse: true);
    _circle1Controller = AnimationController(
      duration: const Duration(seconds: 4),
      vsync: this,
    )..repeat(reverse: true);
    _circle2Controller = AnimationController(
      duration: const Duration(seconds: 5),
      vsync: this,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _blobController.dispose();
    _circle1Controller.dispose();
    _circle2Controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onboarding = context.watch<OnboardingProvider>();
    if (!onboarding.loaded && !onboarding.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<OnboardingProvider>().load();
      });
    }
    final slides0 = onboarding.items.isEmpty
        ? [_fallbackSlide]
        : onboarding.items;
    final loading = onboarding.loading;
    if (loading) {
      return Scaffold(
        backgroundColor: context.themeSurface,
        body: SafeArea(
          child: Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
        ),
      );
    }
    final slides = slides0;
    return Scaffold(
      backgroundColor: context.themeSurface,
      body: SafeArea(
        child: Column(
          children: [
            // Top area - 55vh with illustration (web: flex-1 min-h-[55vh])
            Expanded(
              flex: 55,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Background blob (rounded 3rem, gradient) — theme-aware for dark mode
                  Builder(
                    builder: (context) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      final a1 = isDark ? 0.2 : 0.1;
                      final a2 = isDark ? 0.12 : 0.05;
                      final a3 = isDark ? 0.18 : 0.1;
                      return AnimatedBuilder(
                        animation: _blobController,
                        builder: (_, __) {
                          return Transform.scale(
                            scale: 1.0 + 0.1 * _blobController.value,
                            child: Transform.rotate(
                              angle: 0.05 * _blobController.value * 3.14159,
                              child: Container(
                                margin: EdgeInsets.all(16.w),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(48.r),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      AppColors.primary.withValues(alpha: a1),
                                      AppColors.primary.withValues(alpha: a2),
                                      AppColors.accent.withValues(alpha: a3),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  // Decorative circles — stronger in dark mode for visibility
                  AnimatedBuilder(
                    animation: _circle1Controller,
                    builder: (_, __) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      final alpha = isDark ? 0.28 : 0.15;
                      return Positioned(
                        top: 40.h,
                        right: 40.w,
                        child: Transform.translate(
                          offset: Offset(0, -15 * _circle1Controller.value),
                          child: Container(
                            width: 64.w,
                            height: 64.w,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.primary.withValues(alpha: alpha),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  AnimatedBuilder(
                    animation: _circle2Controller,
                    builder: (_, __) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      final alpha = isDark ? 0.2 : 0.1;
                      return Positioned(
                        bottom: 80.h,
                        left: 32.w,
                        child: Transform.translate(
                          offset: Offset(0, 10 * _circle2Controller.value),
                          child: Container(
                            width: 40.w,
                            height: 40.w,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.primary.withValues(alpha: alpha),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  IndexedStack(
                    index: _current,
                    children: List.generate(
                      slides.length,
                      (i) => _BuildSlideCard(item: slides[i], index: i),
                    ),
                  ),
                ],
              ),
            ),
            // Bottom content area (theme-aware for dark mode)
            Container(
              padding: EdgeInsets.fromLTRB(32.w, 24.h, 32.w, 40.h),
              decoration: BoxDecoration(color: context.themeSurface),
              child: Column(
                children: [
                  // Dots (animated width like web)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      slides.length,
                      (i) => AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: EdgeInsets.symmetric(horizontal: 4.w),
                        height: 8.h,
                        width: i == _current ? 28.w : 8.w,
                        decoration: BoxDecoration(
                          color: i == _current
                              ? AppColors.primary
                              : context.themeOutline,
                          borderRadius: BorderRadius.circular(999.r),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 24.h),
                  // Text (AnimatePresence style)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    transitionBuilder: (child, animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.1),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: Column(
                      key: ValueKey<int>(_current),
                      children: [
                        Text(
                          slides[_current].onboardingTitle,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                            fontSize: 28.sp,
                            fontWeight: FontWeight.w800,
                            color: context.themeFg,
                          ),
                        ),
                        SizedBox(height: 12.h),
                        Text(
                          slides[_current].onboardingDesc,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: 14.sp,
                            color: context.themeMutedFg,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 24.h),
                  if (_current == slides.length - 1) ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                Get.offAll(() => const RegisterScreen()),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: AppColors.primary,
                                width: 2,
                              ),
                              padding: EdgeInsets.symmetric(vertical: 16.h),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20.r),
                              ),
                              foregroundColor: context.themeFg,
                            ),
                            child: Text(
                              'Sign Up',
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 12.w),
                        Expanded(
                          child: GradientButton(
                            borderRadius: 20,
                            label: 'Login',
                            onPressed: () =>
                                Get.offAll(() => const LoginScreen()),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    GradientButton(
                      borderRadius: 20,
                      label: 'Next',
                      onPressed: () {
                        if (_current < slides.length - 1) {
                          setState(() => _current++);
                        }
                      },
                    ),
                    SizedBox(height: 12.h),
                    TextButton(
                      onPressed: () => Get.offAll(() => const RegisterScreen()),
                      child: Text(
                        'Skip',
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlideIconFallback extends StatelessWidget {
  const _SlideIconFallback({required this.index});
  final int index;

  static const _icons = [
    (icon: Icons.videocam_rounded, label: 'Sell with Reels'),
    (icon: Icons.auto_awesome_rounded, label: 'AI-Powered'),
    (icon: Icons.store_rounded, label: 'Buy & Sell'),
  ];

  @override
  Widget build(BuildContext context) {
    final item = _icons[index % _icons.length];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgAlpha = isDark ? 0.18 : 0.06;
    final circleAlpha = isDark ? 0.25 : 0.12;
    return Container(
      color: AppColors.primary.withValues(alpha: bgAlpha),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 96.w,
            height: 96.w,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: circleAlpha),
              shape: BoxShape.circle,
            ),
            child: Icon(item.icon, size: 48.sp, color: AppColors.primary),
          ),
          SizedBox(height: 16.h),
          Text(
            item.label,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Single slide card: API image URL or fallback icon + asset
class _BuildSlideCard extends StatelessWidget {
  const _BuildSlideCard({required this.item, required this.index});

  final OnboardingItem item;
  final int index;

  @override
  Widget build(BuildContext context) {
    final hasImage = item.onboardingImage.isNotEmpty;
    return Container(
      width: 256.w,
      height: 256.w,
      decoration: BoxDecoration(
        color: context.themeSurface,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: context.themeOutline.withValues(alpha: 0.5),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: context.themeFg.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: context.themeFg.withValues(alpha: 0.06),
            blurRadius: 32,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20.r),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _SlideIconFallback(index: index),
            if (hasImage)
              CachedNetworkImage(
                imageUrl: item.onboardingImage,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                placeholder: (_, __) => Center(
                  child: SizedBox(
                    width: 32.w,
                    height: 32.w,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                errorWidget: (_, __, ___) => _SlideIconFallback(index: index),
              )
            else
              Image.asset(
                'assets/images/onboard-${index + 1}.jpg',
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}
