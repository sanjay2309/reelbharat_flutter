import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../core/api/api_constants.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../models/reel_model.dart';
import '../providers/auth_provider.dart';
import '../providers/my_listings_provider.dart';
import '../providers/subscriptions_provider.dart';
import '../services/api_service.dart';
import '../utils/listing_display.dart';
import '../utils/reel_video_watermark_export.dart';
import '../utils/video_url_utils.dart';
import 'boost_reel_screen.dart';
import 'create_reel_screen.dart';
import 'dashboard_screen.dart';
import 'listing_detail_screen.dart';

const _tabs = ['Active', 'Expired'];

String _thumbUrlFor(ReelModel reel) {
  final raw = (reel.reelThumb ?? '').trim();
  if (raw.isEmpty) return '';
  if (raw.startsWith('http')) {
    return raw.replaceAll(' ', '%20');
  }
  // Relative path from API — resolve against uploads base URL.
  final base = ApiConstants.uploadsBaseUrl.endsWith('/')
      ? ApiConstants.uploadsBaseUrl
      : '${ApiConstants.uploadsBaseUrl}/';
  final p = raw.startsWith('/') ? raw.substring(1) : raw;
  return '$base$p'.replaceAll(' ', '%20');
}

class MyListingsScreen extends StatefulWidget {
  const MyListingsScreen({super.key});

  @override
  State<MyListingsScreen> createState() => _MyListingsScreenState();
}

class _MyListingsScreenState extends State<MyListingsScreen> {
  String _activeTab = 'Active';
  String? _fetchedUserId;
  bool _deleting = false;
  bool _reposting = false;
  String? _downloadingReelId;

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
        context.read<MyListingsProvider>().refresh(id);
        // Load subscription so reelDuration is available for download logic.
        context.read<SubscriptionsProvider>().loadMySubscription();
      });
    }
  }

  List<ReelModel> _filteredListings(BuildContext context) {
    final list = context.watch<MyListingsProvider>().listings;
    String st(ReelModel r) => (r.status ?? '').trim().toLowerCase();
    bool isExpiredOrInactive(ReelModel r) {
      final s = st(r);
      return s == 'expired' || s == 'inactive';
    }

    if (_activeTab == 'Expired') {
      return list.where(isExpiredOrInactive).toList();
    }
    // Active tab: everything except expired/inactive (includes pending).
    return list.where((r) => !isExpiredOrInactive(r)).toList();
  }

  Future<void> _onBoostTap(ReelModel reel) async {
    if (reel.isBoosted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Already boosted this reel'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    await Get.to(
      () => BoostReelScreen(
        reelId: reel.id,
        reelTitle: reel.reelTitle,
        reelDuration: reel.reelDuration,
      ),
    );
    if (!mounted) return;
    final uid = context.read<AuthProvider>().user?.id ?? '';
    if (uid.isNotEmpty) {
      await context.read<MyListingsProvider>().refresh(uid);
    }
  }

  Future<void> _confirmAndDelete(ReelModel reel) async {
    if (_deleting) return;
    final rid = int.tryParse(reel.id) ?? 0;
    if (rid <= 0) return;
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete listing?'),
            content: const Text(
              'This will remove your reel. You can’t undo this action.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(
                  'Delete',
                  style: TextStyle(color: AppColors.destructive),
                ),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      final res = await ApiService.deleteReel(reelId: rid);
      if (!mounted) return;
      if (!res.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.message.isNotEmpty ? res.message : 'Delete failed',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      context.read<MyListingsProvider>().removeByReelId(reel.id);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Listing deleted'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    void goHome() {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        Get.offAll(() => const DashboardScreen(initialIndex: 0));
      }
    }

    return PopScope(
      // Poppable whenever a screen is below: iOS's edge swipe needs
      // that, and Android's Back then pops just as the handler would.
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        goHome();
      },
      child: Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(
          child: MobileLayout(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 24.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 2.h),
                  Row(
                    children: [
                      BackButtonApp(onPressed: goHome),
                      SizedBox(width: 12.w),
                      Text(
                        'My Listings',
                        style: GoogleFonts.outfit(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w700,
                          color: context.themeFg,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 16.h),
                  Row(
                    children: _tabs.map((tab) {
                      final isActive = _activeTab == tab;
                      return Padding(
                        padding: EdgeInsets.only(right: 8.w),
                        child: Material(
                          color: isActive ? null : AppColors.muted,
                          borderRadius: BorderRadius.circular(12.r),
                          child: InkWell(
                            onTap: () => setState(() => _activeTab = tab),
                            borderRadius: BorderRadius.circular(12.r),
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 16.w,
                                vertical: 8.h,
                              ),
                              decoration: BoxDecoration(
                                gradient: isActive
                                    ? const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          AppColors.primary,
                                          AppColors.primary,
                                        ],
                                      )
                                    : null,
                                borderRadius: BorderRadius.circular(12.r),
                              ),
                              child: Text(
                                tab,
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w600,
                                  color: isActive
                                      ? AppColors.primaryForeground
                                      : AppColors.mutedForeground,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  SizedBox(height: 24.h),
                  if (context.watch<MyListingsProvider>().loading)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 40.h),
                      child: Center(
                        child: SizedBox(
                          width: 32.w,
                          height: 32.w,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    )
                  else if (_filteredListings(context).isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 40.h),
                      child: Column(
                        children: [
                          Icon(
                            Icons.sell_outlined,
                            size: 48.sp,
                            color: context.themeMutedFg,
                          ),
                          SizedBox(height: 12.h),
                          Text(
                            _activeTab == 'Active'
                                ? 'No active listings'
                                : 'No ${_activeTab.toLowerCase()} listings',
                            style: GoogleFonts.spaceGrotesk(
                              fontSize: 14.sp,
                              color: context.themeMutedFg,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...List.generate(_filteredListings(context).length, (i) {
                      final reel = _filteredListings(context)[i];
                      final thumbUrl = _thumbUrlFor(reel);
                      final priceLabel = formatReelPriceForDisplay(reel.price);
                      final showLoc = hasListingLocationText(reel.location);
                      return Padding(
                        padding: EdgeInsets.only(bottom: 12.h),
                        child: Container(
                          decoration: BoxDecoration(
                            color: context.themeSurface,
                            borderRadius: BorderRadius.circular(16.r),
                            border: Border.all(
                              color: reel.isBoosted
                                  ? AppColors.primary.withValues(alpha: 0.45)
                                  : context.themeOutline,
                              width: 2,
                            ),
                            boxShadow: reel.isBoosted
                                ? [
                                    BoxShadow(
                                      color: AppColors.primary
                                          .withValues(alpha: 0.12),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Stack(
                            clipBehavior: Clip.hardEdge,
                            children: [
                              Padding(
                                padding: EdgeInsets.all(12.w),
                                child: Row(
                            children: [
                              GestureDetector(
                                onTap: () async {
                                  await Get.to(
                                    () => ListingDetailScreen(
                                      id: reel.id,
                                      videoUrl: reel.videoUrl,
                                      title: reel.reelTitle,
                                      location: showLoc ? reel.location : null,
                                      price: priceLabel.isEmpty
                                          ? null
                                          : priceLabel,
                                      seller: reel.fullName,
                                      sellerUserId: reel.userId.isEmpty
                                          ? null
                                          : reel.userId,
                                    ),
                                  );
                                  if (!mounted) return;
                                  final uid =
                                      context.read<AuthProvider>().user?.id ??
                                      '';
                                  if (uid.isNotEmpty) {
                                    await context
                                        .read<MyListingsProvider>()
                                        .refresh(uid);
                                  }
                                },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12.r),
                                  child: thumbUrl.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: thumbUrl,
                                          width: 80.w,
                                          height: 80.w,
                                          fit: BoxFit.cover,
                                          placeholder: (context, url) =>
                                              Container(
                                                width: 80.w,
                                                height: 80.w,
                                                color: AppColors.muted,
                                                child: Icon(
                                                  Icons.image_outlined,
                                                  size: 32.sp,
                                                  color: context.themeMutedFg,
                                                ),
                                              ),
                                          errorWidget: (context, url, error) =>
                                              Container(
                                                width: 80.w,
                                                height: 80.w,
                                                color: AppColors.muted,
                                                child: Icon(
                                                  Icons.image_outlined,
                                                  size: 32.sp,
                                                  color: context.themeMutedFg,
                                                ),
                                              ),
                                        )
                                      : Container(
                                          width: 80.w,
                                          height: 80.w,
                                          color: AppColors.muted,
                                          child: Icon(
                                            Icons.image_outlined,
                                            size: 32.sp,
                                            color: context.themeMutedFg,
                                          ),
                                        ),
                                ),
                              ),
                              SizedBox(width: 12.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: EdgeInsets.only(
                                        right: reel.isBoosted ? 72.w : 0,
                                      ),
                                      child: Text(
                                        reel.reelTitle,
                                        style: GoogleFonts.outfit(
                                          fontSize: 14.sp,
                                          fontWeight: FontWeight.w700,
                                          color: context.themeFg,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (showLoc) ...[
                                      SizedBox(height: 2.h),
                                      Text(
                                        reel.location,
                                        style: GoogleFonts.spaceGrotesk(
                                          fontSize: 11.sp,
                                          color: context.themeMutedFg,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                    if (priceLabel.isNotEmpty) ...[
                                      SizedBox(height: showLoc ? 4.h : 2.h),
                                      Text(
                                        priceLabel,
                                        style: GoogleFonts.outfit(
                                          fontSize: 14.sp,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ],
                                    Text(
                                      '${reel.totalView ?? '0'} views',
                                      style: GoogleFonts.spaceGrotesk(
                                        fontSize: 10.sp,
                                        color: context.themeMutedFg,
                                      ),
                                    ),
                                    // if ((reel.status ?? '').isNotEmpty)
                                    //   Text(
                                    //     reel.status!,
                                    //     style: GoogleFonts.spaceGrotesk(fontSize: 10.sp, fontWeight: FontWeight.w600, color: AppColors.primary),
                                    //   ),
                                    SizedBox(height: 8.h),
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          _ActionBtn(
                                            icon: Icons.edit_outlined,
                                            label: 'Edit',
                                            color: AppColors.primary,
                                            onTap: () => Get.to(
                                              () => CreateReelScreen(
                                                repostSource: reel,
                                                editExisting: true,
                                              ),
                                            ),
                                          ),
                                          SizedBox(width: 10.w),
                                          _ActionBtn(
                                            icon: Icons.delete_outline_rounded,
                                            label: 'Delete',
                                            color: AppColors.destructive,
                                            onTap: _deleting
                                                ? () {}
                                                : () => _confirmAndDelete(reel),
                                          ),
                                          if (!reel.isBoosted) ...[
                                            SizedBox(width: 10.w),
                                            _ActionBtn(
                                              icon: Icons.rocket_launch_outlined,
                                              label: 'Boost',
                                              color: AppColors.primary,
                                              onTap: () => _onBoostTap(reel),
                                            ),
                                          ],
                                          SizedBox(width: 10.w),
                                          _ActionBtn(
                                            icon: _downloadingReelId == reel.id
                                                ? Icons.hourglass_top_rounded
                                                : Icons.download_rounded,
                                            label: _downloadingReelId == reel.id
                                                ? 'Saving…'
                                                : 'Download',
                                            color: AppColors.primary,
                                            onTap: _downloadingReelId != null
                                                ? () {}
                                                : () async {
                                                    final videoUrl =
                                                        normalizeVideoUrl(
                                                          reel.videoUrl,
                                                        );
                                                    if (videoUrl.isEmpty) {
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'No video available to download',
                                                          ),
                                                          behavior:
                                                              SnackBarBehavior
                                                                  .floating,
                                                        ),
                                                      );
                                                      return;
                                                    }
                                                    setState(
                                                      () => _downloadingReelId =
                                                          reel.id,
                                                    );
                                                    final messenger =
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        );
                                                    try {
                                                      bool noWatermark = false;
                                                      try {
                                                        final sub = context.read<SubscriptionsProvider>().current;
                                                        noWatermark = sub?.plan?.reelDuration == 90;
                                                      } catch (_) {}
                                                      await exportWatermarkedVideoFromUrlToGallery(
                                                        context: context,
                                                        videoUrl: videoUrl,
                                                        reelId: reel.id,
                                                        reelTitle: reel.reelTitle,
                                                        skipWatermark: noWatermark,
                                                      );
                                                      if (!mounted) return;
                                                      messenger.showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Download complete',
                                                          ),
                                                          behavior:
                                                              SnackBarBehavior
                                                                  .floating,
                                                        ),
                                                      );
                                                    } catch (e) {
                                                      if (!mounted) return;
                                                      messenger.showSnackBar(
                                                        SnackBar(
                                                          content: Text(
                                                            'Download failed: $e',
                                                          ),
                                                          behavior:
                                                              SnackBarBehavior
                                                                  .floating,
                                                          backgroundColor:
                                                              Colors.red,
                                                        ),
                                                      );
                                                    } finally {
                                                      if (mounted) {
                                                        setState(
                                                          () =>
                                                              _downloadingReelId =
                                                                  null,
                                                        );
                                                      }
                                                    }
                                                  },
                                          ),
                                          if (_activeTab == 'Expired') ...[
                                            SizedBox(width: 10.w),
                                            _ActionBtn(
                                              icon: Icons.repeat_rounded,
                                              label: 'Repost',
                                              color: AppColors.primary,
                                              onTap: _reposting
                                                  ? () {}
                                                  : () async {
                                                      final rid =
                                                          int.tryParse(
                                                            reel.id,
                                                          ) ??
                                                          0;
                                                      if (rid <= 0) {
                                                        if (!mounted) return;
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        ).showSnackBar(
                                                          const SnackBar(
                                                            content: Text(
                                                              'Invalid listing id for repost',
                                                            ),
                                                            behavior:
                                                                SnackBarBehavior
                                                                    .floating,
                                                          ),
                                                        );
                                                        return;
                                                      }
                                                      setState(
                                                        () => _reposting = true,
                                                      );
                                                      try {
                                                        final res =
                                                            await ApiService.repostReel(
                                                              reelId: rid,
                                                            );
                                                        if (!mounted) return;
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        ).showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                              res
                                                                      .message
                                                                      .isNotEmpty
                                                                  ? res.message
                                                                  : (res.success
                                                                        ? 'Repost successful'
                                                                        : 'Repost failed'),
                                                            ),
                                                            behavior:
                                                                SnackBarBehavior
                                                                    .floating,
                                                            backgroundColor:
                                                                res.success
                                                                ? Colors.green
                                                                : Colors.red,
                                                          ),
                                                        );
                                                        if (res.success) {
                                                          final uid =
                                                              context
                                                                  .read<
                                                                    AuthProvider
                                                                  >()
                                                                  .user
                                                                  ?.id ??
                                                              '';
                                                          if (uid.isNotEmpty) {
                                                            context
                                                                .read<
                                                                  MyListingsProvider
                                                                >()
                                                                .clear();
                                                            context
                                                                .read<
                                                                  MyListingsProvider
                                                                >()
                                                                .refresh(uid);
                                                          }
                                                        }
                                                      } finally {
                                                        if (mounted) {
                                                          setState(
                                                            () => _reposting =
                                                                false,
                                                          );
                                                        }
                                                      }
                                                    },
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                              if (reel.isBoosted)
                                const Positioned(
                                  top: 0,
                                  right: 0,
                                  child: _BoostedCornerBadge(),
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                  if (_activeTab == 'Expired')
                    // Padding(
                    //   padding: EdgeInsets.symmetric(vertical: 40.h),
                    //   child: Column(
                    //     children: [
                    //       Icon(Icons.repeat_rounded, size: 40.sp, color: context.themeMutedFg),
                    //       SizedBox(height: 12.h),
                    //       Text(
                    //         'Republish expired listings with a few edits',
                    //         textAlign: TextAlign.center,
                    //         style: GoogleFonts.spaceGrotesk(fontSize: 14.sp, color: context.themeMutedFg),
                    //       ),
                    //     ],
                    //   ),
                    // ),
                    SizedBox(height: 32.h),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// Top-right corner pill on my-listing cards when [ReelModel.isBoosted].
class _BoostedCornerBadge extends StatelessWidget {
  const _BoostedCornerBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, Color(0xFFFF8C42)],
        ),
        borderRadius: BorderRadius.only(
          topRight: Radius.circular(12.r),
          bottomLeft: Radius.circular(12.r),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.35),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.rocket_launch_rounded,
            size: 12.sp,
            color: Colors.white,
          ),
          SizedBox(width: 4.w),
          Text(
            'Boosted',
            style: GoogleFonts.outfit(
              fontSize: 10.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  const _ActionBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.sp, color: color),
          SizedBox(width: 3.w),
          Text(
            label,
            style: GoogleFonts.spaceGrotesk(
              fontSize: 10.sp,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
