import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../core/api/api_constants.dart';
import '../providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import 'dashboard_screen.dart';
import 'my_listings_screen.dart';
import 'saved_listings_screen.dart';
import 'subscription_screen.dart';
import 'notifications_screen.dart';
import 'edit_profile_screen.dart';
import 'settings_screen.dart';
import 'support_form_screen.dart';
import 'privacy_policy_screen.dart';
import 'terms_conditions_screen.dart';

String _formatCount(int n) {
  if (n >= 1000000)
    return '${(n / 1000000).toStringAsFixed(1).replaceAll('.0', '')}M';
  if (n >= 1000)
    return '${(n / 1000).toStringAsFixed(1).replaceAll('.0', '')}K';
  return n.toString();
}

final _menuItems = [
  (
    icon: Icons.sell_outlined,
    label: 'My Listings',
    route: '/my-listings',
    color: AppColors.primary,
  ),
  (
    icon: Icons.favorite_outline_rounded,
    label: 'Saved Listings',
    route: '/saved-listings',
    color: AppColors.destructive,
  ),
  (
    icon: Icons.credit_card_rounded,
    label: 'Subscription Plans',
    route: '/subscription',
    color: Color(0xFF8B5CF6),
  ),
  (
    icon: Icons.notifications_outlined,
    label: 'Notifications',
    route: '/notifications',
    color: Color(0xFFF59E0B),
  ),
  (
    icon: Icons.settings_rounded,
    label: 'Settings',
    route: '/settings',
    color: AppColors.mutedForeground,
  ),
  (
    icon: Icons.help_outline_rounded,
    label: 'Help & Support',
    route: '/support',
    color: Color(0xFF3B82F6),
  ),
  (
    icon: Icons.privacy_tip_outlined,
    label: 'Privacy Policy',
    route: '/privacy',
    color: Color(0xFF64748B),
  ),
  (
    icon: Icons.description_outlined,
    label: 'Terms & Conditions',
    route: '/terms',
    color: Color(0xFF64748B),
  ),
];

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.embedInDashboard = false,
    this.onSwitchTab,
    this.tabActive = true,
  });

  final bool embedInDashboard;
  final ValueChanged<int>? onSwitchTab;

  /// When embedded in [DashboardScreen] [IndexedStack], false while another tab is shown.
  /// Turning true triggers a fresh [ProfileProvider.loadProfile] so counts stay in sync.
  final bool tabActive;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String? _fetchedUserId;

  @override
  void didUpdateWidget(ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.embedInDashboard) return;
    if (widget.tabActive && !oldWidget.tabActive) {
      final id = context.read<AuthProvider>().user?.id;
      if (id == null || id.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final uid = context.read<AuthProvider>().user?.id;
        if (uid == null || uid.isEmpty || uid != id) return;
        context.read<ProfileProvider>().loadProfile(uid);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.read<AuthProvider>().user?.id;
    if (userId != null && userId.isNotEmpty && _fetchedUserId != userId) {
      _fetchedUserId = userId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final id = context.read<AuthProvider>().user?.id;
        if (id == null || id.isEmpty || id != userId) return;
        context.read<ProfileProvider>().loadProfile(id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final profileProvider = context.watch<ProfileProvider>();
    final profile = profileProvider.profile ?? auth.user;
    final loading = profileProvider.loading;
    final name = profile?.fullName ?? auth.userName ?? 'User Name';
    final phone = profile?.mobileNo ?? auth.phone;
    final phoneDisplay = phone != null && phone.isNotEmpty
        ? (phone.length == 10 ? '+91 $phone' : phone)
        : '+91 98765 43210';
    final email = profile?.email;
    final planName = (profile)?.planName;
    final planText = (planName != null && planName.isNotEmpty)
        ? 'Plan: $planName'
        : 'Plan: Free Plan';
    final photoUrl = profile != null && (profile.profilePhoto ?? '').isNotEmpty
        ? ApiConstants.profilePhotoUrl(profile.profilePhoto)
        : null;
    void onBack() {
      if (widget.embedInDashboard && widget.onSwitchTab != null) {
        widget.onSwitchTab!(0);
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        Get.offAll(() => const DashboardScreen(initialIndex: 0));
      }
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        onBack();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Center(
            child: MobileLayout(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: 24.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 16.h),
                    Row(
                      children: [
                        BackButtonApp(onPressed: onBack),
                        SizedBox(width: 12.w),
                        Text(
                          'Profile',
                          style: TextStyle(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.w700,
                            color: context.themeFg,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 24.h),
                    Container(
                      padding: EdgeInsets.all(18.w),
                      decoration: BoxDecoration(
                        color: context.themeSurface,
                        borderRadius: BorderRadius.circular(24.r),
                        border: Border.all(
                          color: context.themeOutline,
                          width: 2,
                        ),
                      ),
                      child: loading
                          ? const _ProfileCardShimmer()
                          : Column(
                              children: [
                                Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(16.r),
                                      child:
                                          photoUrl != null &&
                                              photoUrl.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: photoUrl,
                                              width: 74.w,
                                              height: 74.w,
                                              fit: BoxFit.cover,
                                              placeholder: (_, __) => Container(
                                                width: 74.w,
                                                height: 74.w,
                                                color: context.themeSurface,
                                                child: Icon(
                                                  Icons.person_rounded,
                                                  size: 32.sp,
                                                  color: context.themeMutedFg,
                                                ),
                                              ),
                                              errorWidget: (_, __, ___) =>
                                                  Container(
                                                    width: 74.w,
                                                    height: 74.w,
                                                    color: context.themeSurface,
                                                    child: Icon(
                                                      Icons.person_rounded,
                                                      size: 32.sp,
                                                      color:
                                                          context.themeMutedFg,
                                                    ),
                                                  ),
                                            )
                                          : Container(
                                              width: 74.w,
                                              height: 74.w,
                                              decoration: BoxDecoration(
                                                color: context.themeSurface,
                                                borderRadius:
                                                    BorderRadius.circular(16.r),
                                              ),
                                              child: Icon(
                                                Icons.person_rounded,
                                                size: 32.sp,
                                                color: context.themeMutedFg,
                                              ),
                                            ),
                                    ),
                                    SizedBox(width: 16.w),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            name,
                                            style: GoogleFonts.outfit(
                                              fontSize: 18.sp,
                                              fontWeight: FontWeight.w800,
                                              color: context.themeFg,
                                            ),
                                          ),
                                          Text(
                                            phoneDisplay,
                                            style: GoogleFonts.spaceGrotesk(
                                              fontSize: 14.sp,
                                              color: context.themeMutedFg,
                                            ),
                                          ),
                                          if (email != null &&
                                              email.isNotEmpty) ...[
                                            SizedBox(height: 4.h),
                                            Text(
                                              email,
                                              style: GoogleFonts.spaceGrotesk(
                                                fontSize: 12.sp,
                                                color: context.themeMutedFg,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                          SizedBox(height: 4.h),
                                          Text(
                                            planText,
                                            style: GoogleFonts.spaceGrotesk(
                                              fontSize: 12.sp,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                          SizedBox(height: 4.h),
                                        ],
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => Get.to(
                                        () => const EditProfileScreen(),
                                      ),
                                      child: Container(
                                        padding: EdgeInsets.all(8.w),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            999.r,
                                          ),
                                          border: Border.all(
                                            color: context.themeOutline,
                                            width: 1.5,
                                          ),
                                          color: context.themeSurface,
                                        ),
                                        child: Icon(
                                          Icons.edit_outlined,
                                          size: 18.sp,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 10.h),
                                Divider(color: context.themeOutline),
                                SizedBox(height: 10.h),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () => Get.to(
                                            () => const MyListingsScreen(),
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10.r,
                                          ),
                                          child: Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 6.h,
                                            ),
                                            child: Column(
                                              children: [
                                                Text(
                                                  _formatCount(
                                                    profileProvider
                                                        .listingCount,
                                                  ),
                                                  style: GoogleFonts.outfit(
                                                    fontSize: 18.sp,
                                                    fontWeight: FontWeight.w800,
                                                    color: context.themeFg,
                                                  ),
                                                ),
                                                Text(
                                                  'Listings',
                                                  style:
                                                      GoogleFonts.spaceGrotesk(
                                                        fontSize: 10.sp,
                                                        color: context
                                                            .themeMutedFg,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 1,
                                      height: 32,
                                      color: context.themeOutline,
                                    ),
                                    Expanded(
                                      child: Column(
                                        children: [
                                          Text(
                                            _formatCount(
                                              profileProvider.viewsCount,
                                            ),
                                            style: GoogleFonts.outfit(
                                              fontSize: 18.sp,
                                              fontWeight: FontWeight.w800,
                                              color: context.themeFg,
                                            ),
                                          ),
                                          Text(
                                            'Views',
                                            style: GoogleFonts.spaceGrotesk(
                                              fontSize: 10.sp,
                                              color: context.themeMutedFg,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      width: 1,
                                      height: 32,
                                      color: context.themeOutline,
                                    ),
                                    Expanded(
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () => Get.to(
                                            () => const SavedListingsScreen(),
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10.r,
                                          ),
                                          child: Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 6.h,
                                            ),
                                            child: Column(
                                              children: [
                                                Text(
                                                  _formatCount(
                                                    profileProvider.savedCount,
                                                  ),
                                                  style: GoogleFonts.outfit(
                                                    fontSize: 18.sp,
                                                    fontWeight: FontWeight.w800,
                                                    color: context.themeFg,
                                                  ),
                                                ),
                                                Text(
                                                  'Saved',
                                                  style:
                                                      GoogleFonts.spaceGrotesk(
                                                        fontSize: 10.sp,
                                                        color: context
                                                            .themeMutedFg,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                    SizedBox(height: 20.h),
                    ...List.generate(_menuItems.length, (i) {
                      final item = _menuItems[i];
                      final itemColor = item.route == '/settings'
                          ? context.themeMutedFg
                          : item.color;
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            onTap: () {
                              if (item.route == '/my-listings') {
                                Get.to(() => const MyListingsScreen());
                              } else if (item.route == '/subscription')
                                Get.to(() => const SubscriptionScreen());
                              else if (item.route == '/saved-listings')
                                Get.to(() => const SavedListingsScreen());
                              else if (item.route == '/notifications')
                                Get.to(() => const NotificationsScreen());
                              else if (item.route == '/settings')
                                Get.to(() => const SettingsScreen());
                              else if (item.route == '/support')
                                Get.to(() => const SupportFormScreen());
                              else if (item.route == '/privacy')
                                Get.to(() => const PrivacyPolicyScreen());
                              else if (item.route == '/terms')
                                Get.to(() => const TermsConditionsScreen());
                              else
                                Get.back();
                            },
                            contentPadding: EdgeInsets.symmetric(
                              vertical: 16.h,
                            ),
                            leading: Container(
                              width: 40.w,
                              height: 40.w,
                              decoration: BoxDecoration(
                                color: itemColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12.r),
                              ),
                              child: Icon(
                                item.icon,
                                size: 20.sp,
                                color: itemColor,
                              ),
                            ),
                            title: Text(
                              item.label,
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: context.themeFg,
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              size: 20.sp,
                              color: context.themeMutedFg,
                            ),
                          ),
                          if (i < _menuItems.length - 1)
                            Divider(
                              height: 1,
                              thickness: 1,
                              color: context.themeOutline,
                            ),
                        ],
                      );
                    }),
                    SizedBox(height: 32.h),
                  ],
                ),
              ),
            ),
          ),
        ),
      ), // PopScope
    );
  }
}

class _ProfileCardShimmer extends StatefulWidget {
  const _ProfileCardShimmer();

  @override
  State<_ProfileCardShimmer> createState() => _ProfileCardShimmerState();
}

class _ProfileCardShimmerState extends State<_ProfileCardShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _box({
    required double width,
    required double height,
    BorderRadius? radius,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: radius ?? BorderRadius.circular(8.r),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = context.themeOutline.withValues(alpha: 0.35);
    final highlight = context.themeOutline.withValues(alpha: 0.08);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) {
            final t = _controller.value;
            return LinearGradient(
              begin: Alignment(-1.8 + (2.6 * t), -0.3),
              end: Alignment(-0.8 + (2.6 * t), 0.3),
              colors: [base, highlight, base],
              stops: const [0.2, 0.5, 0.8],
            ).createShader(rect);
          },
          child: child,
        );
      },
      child: Column(
        children: [
          Row(
            children: [
              _box(
                width: 74.w,
                height: 74.w,
                radius: BorderRadius.circular(16.r),
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _box(width: 140.w, height: 16.h),
                    SizedBox(height: 8.h),
                    _box(width: 120.w, height: 12.h),
                    SizedBox(height: 8.h),
                    _box(width: 170.w, height: 11.h),
                    SizedBox(height: 8.h),
                    _box(width: 96.w, height: 11.h),
                  ],
                ),
              ),
              _box(
                width: 34.w,
                height: 34.w,
                radius: BorderRadius.circular(999.r),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          _box(width: double.infinity, height: 1.h, radius: BorderRadius.zero),
          SizedBox(height: 12.h),
          Row(
            children: [
              Expanded(
                child: _box(width: double.infinity, height: 34.h),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: _box(width: double.infinity, height: 34.h),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: _box(width: double.infinity, height: 34.h),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
