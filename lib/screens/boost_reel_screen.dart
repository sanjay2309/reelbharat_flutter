import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../models/plans_model.dart';
import '../providers/auth_provider.dart';
import '../providers/subscriptions_provider.dart';
import 'my_listings_screen.dart';
import 'privacy_policy_screen.dart';
import 'support_form_screen.dart';

/// Boost plans from `GET /plans/get-plans?plan_category=boost` (+ optional `reel_duration`) + activate after payment.
class BoostReelScreen extends StatefulWidget {
  const BoostReelScreen({
    super.key,
    required this.reelId,
    this.reelTitle,
    this.reelDuration,
  });

  final String reelId;
  final String? reelTitle;
  /// Seconds (e.g. 90 from listing). Sent as `reel_duration` query param to [ApiService.getPlans].
  final int? reelDuration;

  @override
  State<BoostReelScreen> createState() => _BoostReelScreenState();
}

class _BoostReelScreenState extends State<BoostReelScreen> {
  int _selectedPlanId = 0;
  bool _showSuccess = false;
  bool _activating = false;
  /// Avoid duplicate fetches; include reel + duration so switching listings reloads plans.
  String? _plansLoadKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.read<AuthProvider>().user?.id ?? '';
    if (userId.isEmpty) return;
    final key =
        '$userId|${widget.reelId.trim()}|${widget.reelDuration ?? 0}';
    if (_plansLoadKey == key) return;
    _plansLoadKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final id = context.read<AuthProvider>().user?.id ?? '';
      if (id.isEmpty || id != userId) return;
      final sp = context.read<SubscriptionsProvider>();
      final rd = widget.reelDuration;
      sp.loadPlans(
        planCategory: 'boost',
        reelDuration: (rd != null && rd > 0) ? rd : null,
      );
    });
  }

  /// Apple's standard licence agreement. Our own terms page has no terms of
  /// sale for App Store purchases yet, and Guideline 3.1.2 requires a working
  /// Terms of Use link beside the purchase.
  static const String _appleEula =
      'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';

  void _openTerms() {
    launchUrl(Uri.parse(_appleEula), mode: LaunchMode.inAppBrowserView);
  }

  /// An App Store boost that could not reach its listing (it was removed)
  /// still comes back as success, so Apple's transaction is finished and the
  /// user is never charged twice. The backend then says so in the message
  /// (and sets `boost_applied: false`), and we must not claim it is active.
  static bool _boostNotApplied(String message) {
    final m = message.toLowerCase();
    return m.contains('could not be applied') ||
        // Wording used by backends from before `boost_applied` existed.
        m.contains('saved on your account');
  }

  Future<void> _showBoostNotApplied(String message) async {
    final contactSupport = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: dctx.themeSurface,
        title: Text('Boost not applied', style: TextStyle(color: dctx.themeFg)),
        content: Text(message, style: TextStyle(color: dctx.themeMutedFg)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            child: const Text('OK'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            child: const Text('Contact support'),
          ),
        ],
      ),
    );
    if (contactSupport == true && mounted) {
      Get.to(() => const SupportFormScreen());
    }
  }

  Future<void> _payAndBoost(PlanItem plan) async {
    if (_activating) return;
    setState(() => _activating = true);
    try {
      final user = context.read<AuthProvider>().user;
      final sp = context.read<SubscriptionsProvider>();
      final reelIdInt = int.tryParse(widget.reelId.trim()) ?? 0;
      // Backstops: only a boost product may be bought here, and on iOS never
      // without the listing it is for — an App Store charge with no reel to
      // apply it to cannot be credited.
      if (!plan.isBoost || (sp.usesAppStore && reelIdInt <= 0)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              plan.isBoost
                  ? 'This listing cannot be boosted right now. Please go back '
                        'to My Listings and try again.'
                  : 'Please wait for the boost options to finish loading.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      // Apple In-App Purchase on iOS, Razorpay elsewhere.
      final r = await sp.purchasePlan(
        plan: plan,
        contact: user?.mobileNo,
        email: user?.email,
        customerName: user?.fullName,
        reelId: reelIdInt > 0 ? reelIdInt : null,
      );
      if (!mounted) return;
      if (r.success && _boostNotApplied(r.message)) {
        unawaited(_showBoostNotApplied(r.message));
      } else if (r.success) {
        setState(() => _showSuccess = true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              r.message.isNotEmpty ? r.message : 'Activation failed',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _activating = false);
    }
  }

  void _retryLoad() {
    final userId = context.read<AuthProvider>().user?.id ?? '';
    if (userId.isNotEmpty) {
      _plansLoadKey =
          '$userId|${widget.reelId.trim()}|${widget.reelDuration ?? 0}';
    }
    final rd = widget.reelDuration;
    context.read<SubscriptionsProvider>().loadPlans(
      planCategory: 'boost',
      reelDuration: (rd != null && rd > 0) ? rd : null,
    );
  }

  /// The loading and error states need a way out too: iPhone has no system
  /// Back button.
  Widget _withBackButton(Widget child) => Stack(
    children: [
      child,
      Padding(
        padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 8.h),
        child: BackButtonApp(onPressed: () => Get.back()),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final subProvider = context.watch<SubscriptionsProvider>();
    final plans = subProvider.activePlans;
    final loading = subProvider.loading;
    final loadError = subProvider.loadError;
    final durations = subProvider.durationLabels;

    if (_showSuccess) {
      final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
      return Scaffold(
        backgroundColor: scaffoldBg,
        body: SafeArea(
          child:    MobileLayout(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24.w),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 96.w,
                    height: 96.w,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [AppColors.primary, AppColors.primary],
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.rocket_launch_rounded,
                      size: 48.sp,
                      color: AppColors.primaryForeground,
                    ),
                  ),
                  SizedBox(height: 24.h),
                  Text(
                    'Boost Activated!',
                    style: TextStyle(
                      fontSize: 24.sp,
                      fontWeight: FontWeight.w800,
                      color: context.themeFg,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'Your listing will get more visibility.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: context.themeMutedFg,
                    ),
                  ),
                  SizedBox(height: 32.h),
                  GradientButton(
                    label: 'View My Listings',
                    onPressed: () => Get.offAll(() => const MyListingsScreen()),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // The provider is shared with the plans screen; until this screen's own
    // load starts, show nothing rather than the other screen's products.
    if ((loading && plans.isEmpty) || subProvider.planCategory != 'boost') {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: _withBackButton(
            Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
        ),
      );
    }

    if (loadError != null || plans.isEmpty) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: _withBackButton(
            Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 32.w),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 48.sp,
                      color: context.themeMutedFg,
                    ),
                    SizedBox(height: 16.h),
                    Text(
                      loadError ?? 'No boost plans available',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14.sp, color: context.themeFg),
                    ),
                    SizedBox(height: 24.h),
                    GradientButton(label: 'Retry', onPressed: _retryLoad),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final activePlan = plans.firstWhere(
      (p) => p.id == _selectedPlanId,
      orElse: () => plans.first,
    );
    if (activePlan.id != _selectedPlanId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedPlanId = activePlan.id);
      });
    }

    final title = (widget.reelTitle ?? '').trim();
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 8.h),
              child: Row(
                children: [
                  BackButtonApp(onPressed: () => Get.back()),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Text(
                      'Boost listing',
                      style: TextStyle(
                        fontSize: 20.sp,
                        fontWeight: FontWeight.w700,
                        color: context.themeFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (title.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 24.w),
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: context.themeMutedFg,
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(24.w, 8.h, 24.w, 0),
              child: Text(
                'Reel #${widget.reelId}',
                style: TextStyle(fontSize: 12.sp, color: context.themeMutedFg),
              ),
            ),
            if (durations.isNotEmpty) ...[
              SizedBox(height: 16.h),
              SizedBox(
                height: 44.h,
                child: ListView.separated(
                  padding: EdgeInsets.symmetric(horizontal: 24.w),
                  scrollDirection: Axis.horizontal,
                  itemCount: durations.length,
                  separatorBuilder: (_, __) => SizedBox(width: 10.w),
                  itemBuilder: (_, i) {
                    final d = durations[i];
                    final selected =
                        (SubscriptionsProvider.parseDurationSeconds(d) ?? -1) ==
                        (subProvider.reelDuration ?? -2);
                    return GestureDetector(
                      onTap: () {
                        subProvider.setDurationLabel(d);
                        final sec = SubscriptionsProvider.parseDurationSeconds(
                          d,
                        );
                        subProvider.loadPlans(
                          planCategory: 'boost',
                          reelDuration: sec,
                        );
                      },
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14.w,
                          vertical: 10.h,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.primary
                              : context.themeSurface,
                          borderRadius: BorderRadius.circular(999.r),
                          border: Border.all(
                            color: selected
                                ? AppColors.primary
                                : context.themeOutline,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            d,
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? AppColors.primaryForeground
                                  : context.themeFg,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            SizedBox(height: 16.h),
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 8.h),
                itemCount: plans.length,
                itemBuilder: (_, i) {
                  final plan = plans[i];
                  final isActive = _selectedPlanId == plan.id;
                  return Padding(
                    padding: EdgeInsets.only(bottom: 16.h),
                    child: Material(
                      color: isActive
                          ? AppColors.primary.withValues(alpha: 0.05)
                          : context.themeSurface,
                      borderRadius: BorderRadius.circular(24.r),
                      child: InkWell(
                        onTap: () => setState(() => _selectedPlanId = plan.id),
                        borderRadius: BorderRadius.circular(24.r),
                        child: Container(
                          padding: EdgeInsets.all(14.w),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24.r),
                            border: Border.all(
                              color: isActive
                                  ? AppColors.primary
                                  : context.themeOutline,
                              width: 2,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.rocket_launch_rounded,
                                    color: AppColors.primary,
                                    size: 22.sp,
                                  ),
                                  SizedBox(width: 10.w),
                                  Expanded(
                                    child: Text(
                                      plan.planType,
                                      style: GoogleFonts.outfit(
                                        fontSize: 16.sp,
                                        fontWeight: FontWeight.w700,
                                        color: context.themeFg,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    subProvider.displayPrice(plan),
                                    style: GoogleFonts.outfit(
                                      fontSize: 18.sp,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 6.h),
                              Text(
                                '${plan.noOfReels} boost • ${plan.reelDuration}s • ${plan.validityMonths > 0 ? '${plan.validityMonths} mo' : plan.planCategory}',
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  color: context.themeMutedFg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 32.h),
              decoration: BoxDecoration(
                color: context.themeSurface,
                border: Border(top: BorderSide(color: context.themeOutline)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Selected',
                            style: GoogleFonts.spaceGrotesk(
                              fontSize: 12.sp,
                              color: context.themeMutedFg,
                            ),
                          ),
                          Text(
                            activePlan.planType,
                            style: GoogleFonts.outfit(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w700,
                              color: context.themeFg,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        subProvider.displayPrice(activePlan),
                        style: GoogleFonts.outfit(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 12.h),
                  GradientButton(
                    label: _activating
                        ? 'Processing…'
                        : (subProvider.usesAppStore ? 'Buy Boost' : 'Pay & boost'),
                    onPressed: _activating
                        ? () {}
                        : () => _payAndBoost(activePlan),
                  ),
                  if (subProvider.usesAppStore) ...[
                    SizedBox(height: 10.h),
                    Text(
                      'One-time purchase of ${subProvider.displayPrice(activePlan)}, '
                      'charged to your Apple ID.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 11.sp,
                        color: context.themeMutedFg,
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(
                          onPressed: _openTerms,
                          child: const Text('Terms of Use'),
                        ),
                        TextButton(
                          onPressed: () =>
                              Get.to(() => const PrivacyPolicyScreen()),
                          child: const Text('Privacy Policy'),
                        ),
                      ],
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
