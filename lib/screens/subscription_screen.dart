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
import 'dashboard_screen.dart';
import 'privacy_policy_screen.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, this.notice});

  /// Why the user was sent here (e.g. blocked from creating a reel). Shown as
  /// an inline banner — a snackbar would sit on top of the Subscribe button.
  final String? notice;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  /// Approx. height of the pinned bottom bar — snackbars are pushed above it
  /// so they never cover the Subscribe button. Taller on iOS, where the bar
  /// also carries the App Store disclosure and Restore Purchases.
  /// The error screen has no bottom bar, so there the snackbar stays low and
  /// does not cover its Retry and Restore buttons.
  double get _bottomBarClearance {
    final sp = context.read<SubscriptionsProvider>();
    if (sp.loadError != null || sp.activePlans.isEmpty) return 16;
    return sp.usesAppStore ? 262 : 172;
  }

  int _selectedPlanId = 0;
  bool _showSuccess = false;
  bool _activating = false;
  String? _fetchedPlansForUserId;

  Future<void> _subscribe(PlanItem plan) async {
    if (_activating) return;
    // Backstop: this screen sells listing plans only. A boost product here
    // would be charged with no listing to apply it to.
    if (plan.isBoost) {
      _showSnack('Please wait for the plans to finish loading.');
      return;
    }
    setState(() => _activating = true);
    try {
      final user = context.read<AuthProvider>().user;
      final sp = context.read<SubscriptionsProvider>();
      // Apple In-App Purchase on iOS, Razorpay elsewhere.
      final r = await sp.purchasePlan(
        plan: plan,
        contact: user?.mobileNo,
        email: user?.email,
        customerName: user?.fullName,
      );
      if (!mounted) return;
      if (r.success) {
        setState(() => _showSuccess = true);
        // Refresh current subscription in background
        context.read<SubscriptionsProvider>().refreshMySubscription();
      } else {
        _showSnack(r.message.isNotEmpty ? r.message : 'Activation failed');
      }
    } finally {
      if (mounted) setState(() => _activating = false);
    }
  }

  /// Apple's standard licence agreement. Our own terms page has no terms of
  /// sale for App Store purchases yet, and Guideline 3.1.2 requires a working
  /// Terms of Use link beside the purchase.
  static const String _appleEula =
      'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';

  void _openTerms() {
    launchUrl(Uri.parse(_appleEula), mode: LaunchMode.inAppBrowserView);
  }

  Future<void> _restore() async {
    if (_activating) return;
    setState(() => _activating = true);
    try {
      final r = await context.read<SubscriptionsProvider>().restorePurchases();
      if (!mounted) return;
      _showSnack(r.message);
    } finally {
      if (mounted) setState(() => _activating = false);
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16.w, 0, 16.w, _bottomBarClearance.h),
        ),
      );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.read<AuthProvider>().user?.id ?? '1';
    if (userId.isEmpty) return;
    if (_fetchedPlansForUserId == userId) return;
    _fetchedPlansForUserId = userId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final id = context.read<AuthProvider>().user?.id ?? '';
      if (id.isEmpty || id != userId) return;
      context.read<SubscriptionsProvider>().loadPlans(
        planCategory: 'subscription',
      );
      // Not loadMySubscription(): it skips while loadPlans is running.
      context.read<SubscriptionsProvider>().refreshMySubscription();
    });
  }

  void _retryLoad() {
    _fetchedPlansForUserId = null;
    context.read<SubscriptionsProvider>().clear();
    context.read<SubscriptionsProvider>().loadPlans(
      planCategory: 'subscription',
    );
    context.read<SubscriptionsProvider>().refreshMySubscription();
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
    // Only a plan that can still be used is shown as "Active"; an expired or
    // used-up one must not hide the notice asking the user to buy a plan.
    final current = (subProvider.current?.isActive ?? false)
        ? subProvider.current
        : null;
    final notice = (widget.notice ?? '').trim();

    if (_showSuccess && plans.isNotEmpty) {
      final plan = plans.firstWhere(
        (p) => p.id == _selectedPlanId,
        orElse: () => plans.first,
      );
      final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
      return Scaffold(
        backgroundColor: scaffoldBg,
        body: Container(
          width: double.infinity,
          height: double.infinity,
          color: scaffoldBg,
          child: SafeArea(
            child: Center(
              child: MobileLayout(
                backgroundColor: scaffoldBg,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 32.w),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 96.w,
                        height: 96.w,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppColors.primary,
                              AppColors.primary.withValues(alpha: 0.8),
                            ],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.workspace_premium_rounded,
                          size: 48.sp,
                          color: AppColors.primaryForeground,
                        ),
                      ),
                      SizedBox(height: 24.h),
                      Text(
                        "You're All Set! 🎉",
                        style: TextStyle(
                          fontSize: 24.sp,
                          fontWeight: FontWeight.w800,
                          color: context.themeFg,
                        ),
                      ),
                      SizedBox(height: 8.h),
                      Text(
                        'Your ${plan.planType} plan is now active. Start creating amazing reels!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: context.themeMutedFg,
                        ),
                      ),
                      SizedBox(height: 32.h),
                      GradientButton(
                        label: 'Create Your First Reel',
                        onPressed: () => Get.offAll(
                          () => const DashboardScreen(initialIndex: 2),
                        ),
                      ),
                      SizedBox(height: 12.h),
                      TextButton(
                        onPressed: () =>
                            Get.offAll(() => const DashboardScreen()),
                        child: Text(
                          'Go to Home',
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // The provider is shared with the Boost screen; until this screen's own
    // load starts, show nothing rather than the other screen's products.
    if ((loading && plans.isEmpty) ||
        subProvider.planCategory != 'subscription') {
      final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
      return Scaffold(
        backgroundColor: scaffoldBg,
        body: Container(
          width: double.infinity,
          height: double.infinity,
          color: scaffoldBg,
          child: SafeArea(
            child: _withBackButton(
              Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),
          ),
        ),
      );
    }

    if (loadError != null || plans.isEmpty) {
      final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
      return Scaffold(
        backgroundColor: scaffoldBg,
        body: Container(
          width: double.infinity,
          height: double.infinity,
          color: scaffoldBg,
          child: SafeArea(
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
                        loadError ?? 'No plans available',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14.sp, color: context.themeFg),
                      ),
                      SizedBox(height: 24.h),
                      GradientButton(label: 'Retry', onPressed: _retryLoad),
                      // Restoring needs no plan list, so it stays reachable
                      // when the plans fail to load.
                      if (subProvider.usesAppStore) ...[
                        SizedBox(height: 8.h),
                        TextButton(
                          onPressed: _activating ? null : _restore,
                          child: const Text('Restore Purchases'),
                        ),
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

    final activePlan = plans.firstWhere(
      (p) => p.id == _selectedPlanId,
      orElse: () => plans.first,
    );
    if (activePlan.id != _selectedPlanId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedPlanId = activePlan.id);
      });
    }
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: scaffoldBg,
        child: SafeArea(
          child: Center(
            child: MobileLayout(
              backgroundColor: scaffoldBg,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 8.h),
                    child: Row(
                      children: [
                        BackButtonApp(onPressed: () => Get.back()),
                        SizedBox(width: 12.w),
                        Text(
                          'Choose Plan',
                          style: TextStyle(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.w700,
                            color: context.themeFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.w),
                    child: Text(
                      'Select a plan to start creating reels',
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: context.themeMutedFg,
                      ),
                    ),
                  ),
                  if (notice.isNotEmpty && current == null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(24.w, 10.h, 24.w, 0),
                      child: Container(
                        padding: EdgeInsets.all(12.w),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(16.r),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: AppColors.primary,
                              size: 18.sp,
                            ),
                            SizedBox(width: 8.w),
                            Expanded(
                              child: Text(
                                notice,
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w700,
                                  color: context.themeFg,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (current != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(24.w, 10.h, 24.w, 0),
                      child: Container(
                        padding: EdgeInsets.all(12.w),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(16.r),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              color: AppColors.primary,
                              size: 18.sp,
                            ),
                            SizedBox(width: 8.w),
                            Expanded(
                              child: Text(
                                'Active: ${current.plan?.planType ?? 'Subscription'} • reels ${current.reelsUsed}/${current.reelsTotal}',
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w700,
                                  color: context.themeFg,
                                ),
                              ),
                            ),
                          ],
                        ),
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
                        separatorBuilder: (context, index) =>
                            SizedBox(width: 10.w),
                        itemBuilder: (_, i) {
                          final d = durations[i];
                          final selected =
                              (SubscriptionsProvider.parseDurationSeconds(d) ??
                                  -1) ==
                              (subProvider.reelDuration ?? -2);
                          return GestureDetector(
                            onTap: () {
                              subProvider.setDurationLabel(d);
                              final sec =
                                  SubscriptionsProvider.parseDurationSeconds(d);
                              subProvider.loadPlans(
                                planCategory: subProvider.planCategory,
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
                  SizedBox(height: 24.h),
                  Expanded(
                    child: ListView.builder(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24.w,
                        vertical: 8.h,
                      ),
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
                              onTap: () =>
                                  setState(() => _selectedPlanId = plan.id),
                              borderRadius: BorderRadius.circular(24.r),
                              child: Container(
                                padding: EdgeInsets.all(10.w),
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
                                    if (plan.isRecommended == 1) ...[
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 12.w,
                                            vertical: 4.h,
                                          ),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                AppColors.primary,
                                                AppColors.primary.withValues(
                                                  alpha: 0.85,
                                                ),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              999.r,
                                            ),
                                          ),
                                          child: Text(
                                            'Recommended',
                                            style: TextStyle(
                                              fontSize: 10.sp,
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  AppColors.primaryForeground,
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(height: 8.h),
                                    ],
                                    Row(
                                      children: [
                                        Container(
                                          width: 48.w,
                                          height: 48.w,
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                AppColors.primary,
                                                AppColors.primary.withValues(
                                                  alpha: 0.8,
                                                ),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              16.r,
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.workspace_premium_rounded,
                                            size: 24.sp,
                                            color: AppColors.primaryForeground,
                                          ),
                                        ),
                                        SizedBox(width: 16.w),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                plan.planType,
                                                style: GoogleFonts.outfit(
                                                  fontSize: 18.sp,
                                                  fontWeight: FontWeight.w700,
                                                  color: context.themeFg,
                                                ),
                                              ),
                                              Row(
                                                children: [
                                                  Text(
                                                    subProvider.displayPrice(plan),
                                                    style: GoogleFonts.outfit(
                                                      fontSize: 24.sp,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: context.themeFg,
                                                    ),
                                                  ),
                                                  Text(
                                                    plan.validityMonths > 0
                                                        ? '/${plan.validityMonths} month'
                                                        : '/reel',
                                                    style: TextStyle(
                                                      fontSize: 12.sp,
                                                      color:
                                                          context.themeMutedFg,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              Text(
                                                '${plan.noOfReels} reels • ${plan.reelDuration}s',
                                                style: TextStyle(
                                                  fontSize: 12.sp,
                                                  color: context.themeMutedFg,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          width: 24.w,
                                          height: 24.w,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: isActive
                                                  ? AppColors.primary
                                                  : context.themeOutline,
                                              width: 2,
                                            ),
                                            color: isActive
                                                ? AppColors.primary
                                                : Colors.transparent,
                                          ),
                                          child: isActive
                                              ? Icon(
                                                  Icons.check,
                                                  size: 14.sp,
                                                  color: AppColors
                                                      .primaryForeground,
                                                )
                                              : null,
                                        ),
                                      ],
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
                      border: Border(
                        top: BorderSide(color: context.themeOutline),
                      ),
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
                                  'Selected plan',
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
                              '${subProvider.displayPrice(activePlan)}${activePlan.validityMonths > 0 ? "/${activePlan.validityMonths} month" : "/reel"}',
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
                              : (subProvider.usesAppStore
                                    ? 'Buy Plan'
                                    : 'Subscribe Now'),
                          onPressed: _activating
                              ? () {}
                              : () => _subscribe(activePlan),
                        ),
                        if (subProvider.usesAppStore) ...[
                          SizedBox(height: 10.h),
                          // Guideline 3.1.2: state what is bought, the price,
                          // the term and how billing works, before purchase.
                          Text(
                            // Every reel posted counts, uploaded or AI-made.
                            '${activePlan.noOfReels} reel${activePlan.noOfReels == 1 ? '' : 's'} (uploaded or AI)'
                            '${activePlan.reelDuration > 0 ? ' · up to ${activePlan.reelDuration}s each' : ''}'
                            '${activePlan.validityMonths > 0 ? ' · valid ${activePlan.validityMonths} month${activePlan.validityMonths == 1 ? '' : 's'}' : ''}. '
                            'One-time payment of ${subProvider.displayPrice(activePlan)}, '
                            'charged to your Apple ID. Does not renew automatically.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.spaceGrotesk(
                              fontSize: 11.sp,
                              height: 1.35,
                              color: context.themeMutedFg,
                            ),
                          ),
                          SizedBox(height: 6.h),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              TextButton(
                                onPressed: _activating ? null : _restore,
                                child: const Text('Restore Purchases'),
                              ),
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
          ),
        ),
      ),
    );
  }
}
