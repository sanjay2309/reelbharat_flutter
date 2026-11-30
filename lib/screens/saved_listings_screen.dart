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
import '../providers/auth_provider.dart';
import '../providers/reels_provider.dart';
import '../providers/saved_listings_provider.dart';
import '../services/api_service.dart';
import 'dashboard_screen.dart';
import 'listing_detail_screen.dart';

class SavedListingsScreen extends StatefulWidget {
  const SavedListingsScreen({super.key});

  @override
  State<SavedListingsScreen> createState() => _SavedListingsScreenState();
}

class _SavedListingsScreenState extends State<SavedListingsScreen> {
  String? _fetchedUserId;
  final Set<String> _removingIds = <String>{};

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
        context.read<SavedListingsProvider>().refresh(id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final savedProvider = context.watch<SavedListingsProvider>();
    final listings = savedProvider.listings;
    final loading = savedProvider.loading;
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
                        'Saved Listings',
                        style: GoogleFonts.outfit(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w700,
                          color: context.themeFg,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 16.h),
                  if (loading)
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
                  else if (listings.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 40.h),
                      child: Column(
                        children: [
                          Icon(
                            Icons.favorite_border_rounded,
                            size: 48.sp,
                            color: context.themeMutedFg,
                          ),
                          SizedBox(height: 12.h),
                          Text(
                            'No saved listings',
                            style: GoogleFonts.spaceGrotesk(
                              fontSize: 14.sp,
                              color: context.themeMutedFg,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...List.generate(listings.length, (i) {
                      final item = listings[i];
                      final removing = _removingIds.contains(item.id);
                      final thumbUrl = item.reelThumb ?? '';
                      return Padding(
                        padding: EdgeInsets.only(bottom: 12.h),
                        child: Container(
                          padding: EdgeInsets.all(12.w),
                          decoration: BoxDecoration(
                            color: context.themeSurface,
                            borderRadius: BorderRadius.circular(16.r),
                            border: Border.all(
                              color: context.themeOutline,
                              width: 2,
                            ),
                          ),
                          child: Row(
                            children: [
                              GestureDetector(
                                onTap: () async {
                                  await Get.to(
                                    () => ListingDetailScreen(
                                      id: item.reelId,
                                      videoUrl: item.videoUrl,
                                      title: item.reelTitle,
                                    ),
                                  );
                                  if (!mounted) return;
                                  final uid =
                                      context.read<AuthProvider>().user?.id ??
                                      '';
                                  if (uid.isNotEmpty) {
                                    await context
                                        .read<SavedListingsProvider>()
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
                                          placeholder: (_, __) => Container(
                                            width: 80.w,
                                            height: 80.w,
                                            color: AppColors.muted,
                                            child: Icon(
                                              Icons.image_outlined,
                                              size: 32.sp,
                                              color: context.themeMutedFg,
                                            ),
                                          ),
                                          errorWidget: (_, __, ___) =>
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
                                    Text(
                                      item.reelTitle,
                                      style: GoogleFonts.outfit(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w700,
                                        color: context.themeFg,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '${item.totalView ?? '0'} views',
                                      style: GoogleFonts.spaceGrotesk(
                                        fontSize: 10.sp,
                                        color: context.themeMutedFg,
                                      ),
                                    ),
                                    SizedBox(height: 8.h),
                                    Row(
                                      children: [
                                        _ActionBtn(
                                          icon: Icons.visibility_outlined,
                                          label: 'View',
                                          color: AppColors.primary,
                                          onTap: () async {
                                            await Get.to(
                                              () => ListingDetailScreen(
                                                id: item.reelId,
                                                videoUrl: item.videoUrl,
                                                title: item.reelTitle,
                                              ),
                                            );
                                            if (!mounted) return;
                                            final uid =
                                                context
                                                    .read<AuthProvider>()
                                                    .user
                                                    ?.id ??
                                                '';
                                            if (uid.isNotEmpty) {
                                              await context
                                                  .read<SavedListingsProvider>()
                                                  .refresh(uid);
                                            }
                                          },
                                        ),
                                        SizedBox(width: 12.w),
                                        _ActionBtn(
                                          icon: Icons.bookmark_remove_outlined,
                                          label: removing
                                              ? 'Removing...'
                                              : 'Remove',
                                          color: AppColors.destructive,
                                          onTap: () async {
                                            final userId =
                                                context
                                                    .read<AuthProvider>()
                                                    .user
                                                    ?.id ??
                                                '';
                                            if (userId.isEmpty) return;
                                            if (_removingIds.contains(item.id))
                                              return;
                                            final reelIdNum = int.tryParse(
                                              item.reelId,
                                            );
                                            if (reelIdNum == null) return;

                                            setState(
                                              () => _removingIds.add(item.id),
                                            );
                                            try {
                                              final savedProvider = context
                                                  .read<
                                                    SavedListingsProvider
                                                  >();
                                              final messenger =
                                                  ScaffoldMessenger.of(context);
                                              final res =
                                                  await ApiService.saveList(
                                                    userId,
                                                    reelIdNum,
                                                    isSave: false,
                                                  );
                                              if (!mounted) return;
                                              if (res.success) {
                                                savedProvider.removeLocally(
                                                  item.id,
                                                );
                                                context
                                                    .read<ReelsProvider>()
                                                    .setSaveStatus(
                                                      reelIdNum,
                                                      false,
                                                    );
                                              } else {
                                                messenger.showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      res.message.isNotEmpty
                                                          ? res.message
                                                          : 'Could not remove',
                                                    ),
                                                    behavior: SnackBarBehavior
                                                        .floating,
                                                    backgroundColor: Colors.red,
                                                  ),
                                                );
                                              }
                                            } catch (_) {
                                              if (!mounted) return;
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                const SnackBar(
                                                  content: Text(
                                                    'Network error. Please try again.',
                                                  ),
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                  backgroundColor: Colors.red,
                                                ),
                                              );
                                            } finally {
                                              if (mounted) {
                                                setState(
                                                  () => _removingIds.remove(
                                                    item.id,
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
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
