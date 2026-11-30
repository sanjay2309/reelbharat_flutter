import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:video_player/video_player.dart';
import '../core/controllers/app_update_controller.dart';
import '../core/route_observer.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../models/category_model.dart';
import '../utils/categories_with_all.dart';
import '../utils/listing_display.dart';
import '../utils/video_playback_helper.dart';
import '../utils/video_size_utils.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/notifications_provider.dart';
import '../providers/reels_provider.dart';
import '../providers/saved_listings_provider.dart';
import '../services/api_service.dart';
import '../services/blocked_users_service.dart';
import '../core/widgets/exit_confirm_dialog.dart';
import '../core/widgets/gradient_button.dart';
import '../widgets/home_bottom_nav.dart';
import '../widgets/home_category_slider.dart';
import 'dashboard_screen.dart';
import 'create_reel_screen.dart';
import 'listing_detail_screen.dart';
import 'notifications_screen.dart';
import 'search_screen.dart';
import 'user_reels_screen.dart';

String _formatCount(int n) {
  if (n >= 1000)
    return '${(n / 1000).toStringAsFixed(1).replaceAll('.0', '')}K';
  return n.toString();
}


class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.embedInDashboard = false,
    this.tabActive = true,
  });

  final bool embedInDashboard;

  /// When Home is kept alive in an IndexedStack, this toggles playback on tab switch.
  final bool tabActive;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware {
  final _pageController = PageController();
  int _currentIndex = 0;
  bool _shownEmptyDialog = false;
  bool _routeSubscribed = false;
  bool _shareInProgress = false;
  final Set<int> _recreateLoadingIds = <int>{};
  bool _updateCheckScheduled = false;
  VideoPlayerController? _preloadedController;
  String? _preloadedVideoUrl;
  bool _preloadInProgress = false;
  String? _notificationsRequestedForUserId;
  bool _isMuted = false;
  bool _reportSubmitting = false;

  /// Coalesces [didChangeDependencies] post-frames so we do not queue many [loadReels] callbacks.
  int _reelsDepsCallbackGen = 0;

  /// False when another route (e.g. listing) covers home — pause reels, keep position.
  bool _homeRouteVisible = true;

  /// Last category we aligned [PageController] + [_currentIndex] with (fixes stale index after category change).
  String _pageSyncedForCategory = '';
  int _feedLayoutGeneration = 0;

  Future<void> _recreateReel(int reelId, String sellerUserId) async {
    if (reelId <= 0) return;
    if (_recreateLoadingIds.contains(reelId)) return;
    setState(() => _recreateLoadingIds.add(reelId));
    try {
        String? feedCreationMethod;
        int? feedLanguageId;
        try {
        final feed = context.read<ReelsProvider>().reels;
        for (final r in feed) {
          if (r.id == reelId) {
            feedCreationMethod = r.creationMethod;
            feedLanguageId = r.languageId;
            break;
          }
        }
      } catch (_) {}

      final detail = await ApiService.getReelDetail(
        reelId.toString(),
        userId: sellerUserId.trim().isEmpty ? null : sellerUserId.trim(),
      );
      if (!mounted) return;
      if (detail == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not load listing details'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      final merged = detail.withCreationMethodFallback(
        feedCreationMethod,
        feedLanguageId: feedLanguageId,
      );
      Get.to(() => CreateReelScreen(repostSource: merged));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Network error. Please try again.'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _recreateLoadingIds.remove(reelId));
      }
    }
  }

  Future<void> _openReportSheet(
    int reelId, {
    required String userId,
    required String sellerName,
  }) async {
    if (reelId <= 0) return;
    const reasons = <String>[
      'Inappropriate content',
      'Spam',
      'Fraud / Scam',
      'Harassment',
      'Copyright',
      'Other',
    ];
    final reasonCtrl = TextEditingController(text: reasons.first);
    final descCtrl = TextEditingController();

    Future<void> submit() async {
      if (_reportSubmitting) return;
      final reason = reasonCtrl.text.trim();
      final desc = descCtrl.text.trim();
      if (reason.isEmpty || desc.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please select a reason and enter description'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      setState(() => _reportSubmitting = true);
      try {
        final res = await ApiService.reportReel(
          reelId: reelId,
          reason: reason,
          description: desc,
        );
        if (!mounted) return;
        Navigator.of(context).pop(); // close sheet
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.message.isNotEmpty
                  ? res.message
                  : (res.success ? 'Reported' : 'Could not report'),
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: res.success ? Colors.green : Colors.red,
          ),
        );
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Network error. Please try again.'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
      } finally {
        if (mounted) setState(() => _reportSubmitting = false);
      }
    }

    Future<void> blockUser() async {
      final id = userId.trim();
      if (id.isEmpty) return;
      final who = sellerName.trim().isEmpty ? 'this user' : sellerName.trim();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dctx) => AlertDialog(
          backgroundColor: dctx.themeSurface,
          title: Text('Block $who?', style: TextStyle(color: dctx.themeFg)),
          content: Text(
            'You will stop seeing reels from $who. You can undo this from '
            'Settings > Blocked Accounts.',
            style: TextStyle(color: dctx.themeMutedFg),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dctx).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dctx).pop(true),
              child: Text(
                'Block',
                style: TextStyle(color: AppColors.destructive),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await BlockedUsersService.instance.block(id, name: sellerName.trim());
      if (!mounted) return;
      // Drop the blocked user's reels out of the already-loaded feed.
      context.read<ReelsProvider>().refreshFilters();
      Navigator.of(context).pop(); // close sheet
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Blocked $who'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              decoration: BoxDecoration(
                color: context.themeSurface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
                border: Border.all(color: context.themeOutline),
              ),
              padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 16.h),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42.w,
                      height: 4.h,
                      decoration: BoxDecoration(
                        color: context.themeMutedFg.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  SizedBox(height: 14.h),
                  Text(
                    'Report or block',
                    style: GoogleFonts.outfit(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w700,
                      color: context.themeFg,
                    ),
                  ),
                  SizedBox(height: 12.h),
                  if (userId.trim().isNotEmpty) ...[
                    InkWell(
                      onTap: blockUser,
                      borderRadius: BorderRadius.circular(14.r),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 10.h,
                          horizontal: 4.w,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.block_rounded,
                              size: 20.sp,
                              color: AppColors.destructive,
                            ),
                            SizedBox(width: 10.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Block this user',
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.destructive,
                                    ),
                                  ),
                                  SizedBox(height: 2.h),
                                  Text(
                                    'Hide every reel from this account',
                                    style: TextStyle(
                                      fontSize: 11.sp,
                                      color: ctx.themeMutedFg,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 20.sp,
                              color: ctx.themeMutedFg,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(color: ctx.themeOutline, height: 20.h),
                  ],
                  Text(
                    'Reason',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: context.themeMutedFg,
                    ),
                  ),
                  SizedBox(height: 6.h),
                  DropdownButtonFormField<String>(
                    value: reasonCtrl.text,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: context.themeSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: BorderSide(
                          color: context.themeOutline,
                          width: 2,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: BorderSide(
                          color: context.themeOutline,
                          width: 2,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: const BorderSide(
                          color: AppColors.primary,
                          width: 2,
                        ),
                      ),
                    ),
                    items: reasons
                        .map(
                          (r) => DropdownMenuItem(
                            value: r,
                            child: Text(
                              r,
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: context.themeFg,
                              ),
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (v) {
                      if (v == null) return;
                      reasonCtrl.text = v;
                    },
                  ),
                  SizedBox(height: 12.h),
                  Text(
                    'Description',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: context.themeMutedFg,
                    ),
                  ),
                  SizedBox(height: 6.h),
                  TextField(
                    controller: descCtrl,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: 'Write details...',
                      filled: true,
                      fillColor: context.themeSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: BorderSide(
                          color: context.themeOutline,
                          width: 2,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: BorderSide(
                          color: context.themeOutline,
                          width: 2,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: const BorderSide(
                          color: AppColors.primary,
                          width: 2,
                        ),
                      ),
                    ),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w500,
                      color: context.themeFg,
                    ),
                  ),
                  SizedBox(height: 14.h),
                  GradientButton(
                    label: _reportSubmitting
                        ? 'Submitting...'
                        : 'Submit report',
                    onPressed: _reportSubmitting ? () {} : submit,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_updateCheckScheduled) {
      _updateCheckScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Get.find<AppUpdateController>().checkForPlayStoreUpdate();
      });
    }
    final userId = context.read<AuthProvider>().user?.id;
    if (userId != null &&
        userId.isNotEmpty &&
        _notificationsRequestedForUserId != userId) {
      _notificationsRequestedForUserId = userId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<NotificationsProvider>().load(userId);
        context.read<NotificationsProvider>().refreshUnreadCount();
      });
    }
    final cp = context.read<CategoriesProvider>();
    if (!cp.loaded && !cp.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final c = context.read<CategoriesProvider>();
        if (!c.loaded && !c.loading) c.loadCategories();
      });
    }
    if (cp.loaded && cp.categories.isNotEmpty) {
      final route = ModalRoute.of(context);
      if (route is ModalRoute<void> && !_routeSubscribed) {
        appRouteObserver.subscribe(this, route);
        _routeSubscribed = true;
      }
      final uid = context.read<AuthProvider>().user?.id;
      // Single deferred path for initial/sync load (matches slider: default "All", blank API id).
      // Coalesce: rapid didChangeDependencies only runs the latest callback once.
      final gen = ++_reelsDepsCallbackGen;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _reelsDepsCallbackGen) return;
        final cp2 = context.read<CategoriesProvider>();
        if (!cp2.loaded || cp2.categories.isEmpty) return;
        final sliderCats = categoriesWithAllFirst(cp2.categories);
        if (sliderCats.isEmpty) return;
        final rp = context.read<ReelsProvider>();
        if (rp.activeCategory.isEmpty) {
          rp.setCategory('All');
        }
        final categoryId = _categoryIdFor(rp.activeCategory, sliderCats);
        rp.loadReels(categoryId, sliderCats, userId: uid);
      });
    }
  }

  void _subscribeRouteIfNeeded() {
    final route = ModalRoute.of(context);
    if (route is ModalRoute<void> && !_routeSubscribed) {
      appRouteObserver.subscribe(this, route);
      _routeSubscribed = true;
    }
  }

  void _onHomeCategorySelected(String name) {
    final cp = context.read<CategoriesProvider>();
    if (!cp.loaded) return;
    final sliderCats = categoriesWithAllFirst(cp.categories);
    final rp = context.read<ReelsProvider>();
    final prev = rp.activeCategory.isEmpty ? 'All' : rp.activeCategory;
    final uid = context.read<AuthProvider>().user?.id;
    rp.setCategory(name);
    final catId = _categoryIdFor(name, sliderCats);
    if (prev != name) {
      _preloadedController?.dispose();
      _preloadedController = null;
      _preloadedVideoUrl = null;
      _preloadInProgress = false;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
      setState(() => _currentIndex = 0);
    }
    rp.loadReels(catId, sliderCats, userId: uid);
  }

  @override
  void didPushNext() {
    super.didPushNext();
    if (!mounted) return;
    // Free the preloaded decoder while another screen is on top. Android allows
    // only a handful of concurrent hardware video decoders; holding ours makes
    // the next screen's player fail with "Decoder init failed".
    _preloadedController?.dispose();
    _preloadedController = null;
    _preloadedVideoUrl = null;
    _preloadInProgress = false;
    setState(() => _homeRouteVisible = false);
  }

  @override
  void didPopNext() {
    super.didPopNext();
    if (!mounted) return;
    setState(() => _homeRouteVisible = true);
  }

  String _categoryIdFor(String activeCategory, List<CategoryModel> categories) {
    // Return blank id for "All"
    if (activeCategory == 'All') return '';
    for (final c in categories) {
      if (c.categoryName == activeCategory) return c.id;
    }
    return '';
  }

  @override
  void dispose() {
    if (_routeSubscribed) appRouteObserver.unsubscribe(this);
    _preloadedController?.dispose();
    _preloadedController = null;
    _preloadedVideoUrl = null;
    _pageController.dispose();
    super.dispose();
  }

  void _startPreloadFirstVideo(String rawUrl) async {
    if (rawUrl.isEmpty || _preloadInProgress) return;
    if (_preloadedVideoUrl == rawUrl) return;
    _preloadedController?.dispose();
    _preloadedController = null;
    _preloadedVideoUrl = null;
    _preloadInProgress = true;
    try {
      VideoPlayerController? ctrl;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          debugPrint(
            '[HomePreload] ${attempt == 0 ? "cache-proxy" : "direct"} attempt for $rawUrl',
          );
          ctrl = attempt == 0
              ? await reelVideoController(rawUrl)
              : await reelVideoControllerDirect(rawUrl);
          if (ctrl == null) continue;
          await ctrl.initialize().timeout(
            const Duration(seconds: 90),
            onTimeout: () {
              ctrl?.dispose();
              throw Exception('Preload timeout');
            },
          );
          await waitForNonZeroVideoSize(ctrl);
          debugPrint(
            '[HomePreload] ${attempt == 0 ? "cache-proxy" : "direct"} success',
          );
          break;
        } catch (_) {
          await ctrl?.dispose();
          ctrl = null;
        }
      }
      if (ctrl == null) {
        if (mounted) setState(() => _preloadInProgress = false);
        return;
      }
      if (!mounted) {
        ctrl.dispose();
        return;
      }
      ctrl.setLooping(true);
      await ctrl.setVolume(_isMuted ? 0 : 1);
      setState(() {
        _preloadedController = ctrl;
        _preloadedVideoUrl = rawUrl;
        _preloadInProgress = false;
      });
    } catch (_) {
      if (mounted) setState(() => _preloadInProgress = false);
    }
  }

  Future<void> _refreshReels() async {
    final cp = context.read<CategoriesProvider>();
    final rp = context.read<ReelsProvider>();
    if (!cp.loaded) return;
    final sliderCats = categoriesWithAllFirst(cp.categories);
    if (sliderCats.isEmpty) return;
    final categoryId = _categoryIdFor(rp.activeCategory, sliderCats);
    rp.clearLastLoadedCategoryId();
    final uid = context.read<AuthProvider>().user?.id;
    await rp.loadReels(categoryId, sliderCats, userId: uid);
  }

  Future<void> _showExitDialog() async {
    final shouldExit = await ExitConfirmDialog.show();
    if (shouldExit == true && mounted) {
      SystemNavigator.pop();
    }
  }

  void _scheduleFeedStartForCategory(String activeCategory) {
    if (activeCategory.isEmpty) return;
    if (_pageSyncedForCategory == activeCategory) return;
    final gen = ++_feedLayoutGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _feedLayoutGeneration) return;
      final cur = context.read<ReelsProvider>().activeCategory;
      if (cur != activeCategory) return;

      _pageSyncedForCategory = cur;
      _preloadedController?.dispose();
      _preloadedController = null;
      _preloadedVideoUrl = null;
      _preloadInProgress = false;

      setState(() => _currentIndex = 0);
      _jumpPageViewToStart(attempt: 0);
    });
  }

  void _jumpPageViewToStart({int attempt = 0}) {
    if (!mounted || attempt > 10) return;
    if (_pageController.hasClients) {
      final n = context.read<ReelsProvider>().filteredReels.length;
      if (n > 0) {
        _pageController.jumpToPage(0);
      }
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpPageViewToStart(attempt: attempt + 1);
    });
  }

  void _maybeShowEmptyReelsPopup(bool reelsEmpty, bool loading) {
    if (reelsEmpty && !loading && !_shownEmptyDialog && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _shownEmptyDialog) return;
        setState(() => _shownEmptyDialog = true);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('No reels', style: TextStyle(fontSize: 18.sp)),
            content: Text(
              'No reels in this category. Try another category.',
              style: TextStyle(fontSize: 14.sp),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      });
    }
    if (!reelsEmpty && _shownEmptyDialog && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _shownEmptyDialog = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reelsProvider = context.watch<ReelsProvider>();
    final categoriesProvider = context.watch<CategoriesProvider>();
    final categories = categoriesWithAllFirst(categoriesProvider.categories);
    final notificationCount = context
        .watch<NotificationsProvider>()
        .unreadCount;
    final reels = reelsProvider.filteredReels;
    final loading = reelsProvider.loading;
    final cp = categoriesProvider;
    // Don't show "no reels" until categories are ready and first get-reels call has finished.
    final categoriesPending = cp.loading || !cp.loaded;
    final waitingFirstReelsFetch =
        cp.loaded &&
        categories.isNotEmpty &&
        !reelsProvider.reelsFetchCompleted;
    final effectiveLoading =
        categoriesPending || loading || waitingFirstReelsFetch;

    _subscribeRouteIfNeeded();

    _scheduleFeedStartForCategory(reelsProvider.activeCategory);
    _maybeShowEmptyReelsPopup(reels.isEmpty, effectiveLoading);

    if (reels.isNotEmpty) {
      // No stand-in video: a reel without a video_url shows its own poster.
      // Substituting Google's sample clips made unlicensed third-party footage
      // appear as real listings (App Review guideline 2.1 / 5.2).
      final firstUrl = reels[0].videoUrl;
      if (_preloadedVideoUrl != firstUrl && !_preloadInProgress) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _startPreloadFirstVideo(firstUrl);
          }
        });
      }
    }

    return PopScope(
      canPop: widget.embedInDashboard,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !widget.embedInDashboard) _showExitDialog();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    // Content: PageView, loader, or empty message
                    if (reels.isNotEmpty)
                      RefreshIndicator(
                        onRefresh: _refreshReels,
                        color: AppColors.primary,
                        child: PageView.builder(
                          key: ValueKey(reelsProvider.activeCategory),
                          controller: _pageController,
                          scrollDirection: Axis.vertical,
                          allowImplicitScrolling: true,
                          physics: const ClampingScrollPhysics(),
                          onPageChanged: (i) => setState(() {
                            _currentIndex = i;
                            // Prefetch next page when user nears the end.
                            if (i >= reels.length - 2) {
                              final rp = context.read<ReelsProvider>();
                              final uid =
                                  context.read<AuthProvider>().user?.id ?? '';
                              final sliderCats = categoriesWithAllFirst(
                                context.read<CategoriesProvider>().categories,
                              );
                              rp.loadMore(sliderCats, userId: uid);
                            }
                          }),
                          itemCount: reels.length,
                          itemBuilder: (_, i) {
                            final reel = reels[i];
                            final videoUrl = reel.videoUrl;
                            final isFirst = i == 0;
                            final preloaded =
                                isFirst && _preloadedVideoUrl == videoUrl
                                ? _preloadedController
                                : null;
                            final preloadedUrl = isFirst
                                ? _preloadedVideoUrl
                                : null;
                            return RepaintBoundary(
                              child: _ReelCard(
                                key: ValueKey('${reel.id}_$videoUrl'),
                                videoUrl: videoUrl,
                                thumbUrl: reel.thumbUrl,
                                script: reel.script,
                                isBoosted: reel.isBoosted,
                                isActive: i == _currentIndex,
                                shouldPrepare: (i - _currentIndex).abs() <= 1,
                                routeVisible:
                                    _homeRouteVisible && widget.tabActive,
                                isMuted: _isMuted,
                                onToggleMute: () {
                                  if (!mounted) return;
                                  setState(() => _isMuted = !_isMuted);
                                },
                                preloadedController: preloaded,
                                preloadedVideoUrl: preloadedUrl,
                                onPreloadConsumed: isFirst
                                    ? () {
                                        if (!mounted) return;
                                        setState(() {
                                          _preloadedController = null;
                                          _preloadedVideoUrl = null;
                                        });
                                      }
                                    : null,
                                reelId: reel.id,
                                title: reel.title,
                                seller: reel.seller,
                                location: reel.location,
                                price: reel.price,
                                time: reel.time,
                                likes: reel.likes,
                                comments: reel.comments,
                                shares: reel.shares,
                                saves: reel.saves,
                                isLiked: reelsProvider.liked.contains(reel.id),
                                isSaved: reelsProvider.saved.contains(reel.id),
                                shareLoading: _shareInProgress,
                                recreateLoading: _recreateLoadingIds.contains(
                                  reel.id,
                                ),
                                onLike: () async {
                                  final userId =
                                      context.read<AuthProvider>().user?.id ??
                                      '';
                                  await reelsProvider.submitLike(
                                    userId,
                                    reel.id,
                                  );
                                },
                                onSave: () async {
                                  final userId =
                                      context.read<AuthProvider>().user?.id ??
                                      '';
                                  await reelsProvider.submitSave(
                                    userId,
                                    reel.id,
                                  );
                                  if (!context.mounted || userId.isEmpty) {
                                    return;
                                  }
                                  final savedProvider = context
                                      .read<SavedListingsProvider>();
                                  if (reelsProvider.saved.contains(reel.id)) {
                                    await savedProvider.refresh(userId);
                                  } else {
                                    savedProvider.removeReelLocally(
                                      reel.id.toString(),
                                    );
                                  }
                                },
                                onRecreate: () =>
                                    _recreateReel(reel.id, reel.userId),
                                onOpenListing: () {
                                  Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => ListingDetailScreen(
                                        id: reel.id.toString(),
                                        videoUrl: videoUrl,
                                        preferPassedVideoUrl: true,
                                        thumbnailUrl: reel.thumbUrl.isEmpty
                                            ? null
                                            : reel.thumbUrl,
                                        title: reel.title,
                                        location: reel.location,
                                        price: reel.price,
                                        seller: reel.seller,
                                        time: reel.time,
                                        sellerUserId: reel.userId.isEmpty
                                            ? null
                                            : reel.userId,
                                      ),
                                    ),
                                  );
                                },
                                onShare: () async {
                                  if (_shareInProgress) return;
                                  setState(() => _shareInProgress = true);
                                  try {
                                    final text = reel.videoUrl.isNotEmpty
                                        ? '${reel.title}\n${reel.videoUrl}'
                                        : reel.title;
                                    await SharePlus.instance.share(
                                      ShareParams(
                                        text: text,
                                        subject: reel.title,
                                      ),
                                    );
                                    // Home feed: do not call share-count API (as requested).
                                  } finally {
                                    if (mounted)
                                      setState(() => _shareInProgress = false);
                                  }
                                },
                                onReport: () => _openReportSheet(
                                  reel.id,
                                  userId: reel.userId,
                                  sellerName: reel.seller,
                                ),
                                onSellerTap: reel.userId.trim().isEmpty
                                    ? null
                                    : () {
                                        Navigator.of(context).push<void>(
                                          MaterialPageRoute<void>(
                                            builder: (_) => UserReelsScreen(
                                              userId: reel.userId.trim(),
                                              sellerDisplayName: reel.seller,
                                            ),
                                          ),
                                        );
                                      },
                              ),
                            );
                          },
                        ),
                      )
                    else if (effectiveLoading)
                      Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      )
                    else
                      _EmptyReelsView(
                        activeCategory: reelsProvider.activeCategory,
                      ),
                    if (!widget.embedInDashboard)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: HomeBottomNav(
                          currentIndex: 0,
                          onTabSelected: (i) => Get.offAll(
                            () => DashboardScreen(initialIndex: i),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      top: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(5.w, 5.h, 5.w, 5.h),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                RichText(
                                  text: TextSpan(
                                    style: GoogleFonts.outfit(
                                      fontSize: 20.sp,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.5,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: 'Reel',
                                        style: TextStyle(color: Colors.white),
                                      ),
                                      TextSpan(
                                        text: 'Bharat',
                                        style: TextStyle(
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    GestureDetector(
                                      onTap: () => Get.to(
                                        () => const NotificationsScreen(),
                                      ),
                                      child: Container(
                                        width: 40.w,
                                        height: 40.w,
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: 0.15,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Icon(
                                              Icons.notifications_outlined,
                                              size: 20.sp,
                                              color: Colors.white,
                                            ),
                                            if (notificationCount > 0)
                                              Positioned(
                                                top: 2,
                                                right: 2,
                                                child: Container(
                                                  width: 16.w,
                                                  height: 16.w,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: AppColors
                                                            .destructive,
                                                        shape: BoxShape.circle,
                                                      ),
                                                  child: Center(
                                                    child: Text(
                                                      notificationCount > 99
                                                          ? '99+'
                                                          : notificationCount
                                                                .toString(),
                                                      style: TextStyle(
                                                        fontSize: 8.sp,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 12.w),
                                    GestureDetector(
                                      onTap: () =>
                                          Get.to(() => const SearchScreen()),
                                      child: Container(
                                        width: 40.w,
                                        height: 40.w,
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: 0.15,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons.search_rounded,
                                          size: 20.sp,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(5.w, 5.h, 5.w, 0.h),
                            child: HomeCategorySlider(
                              // always ensure "All" present
                              active: reelsProvider.activeCategory.isEmpty
                                  ? 'All'
                                  : reelsProvider.activeCategory,
                              onChanged: _onHomeCategorySelected,
                              categories: categories,
                            ),
                          ),
                          // No title, no bar: an empty one showed as a
                          // blank white strip over the reel.
                          if (reels.isNotEmpty &&
                              _currentIndex >= 0 &&
                              _currentIndex < reels.length &&
                              reels[_currentIndex].title.trim().isNotEmpty)
                            Padding(
                              padding: EdgeInsets.fromLTRB(0, 10.h, 0, 0),
                              child: Align(
                                alignment: Alignment.center,
                                child: Container(
                                  width: double.infinity,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 8.w,
                                    vertical: 7.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.5),
                                  ),
                                  child: Text(
                                    reels[_currentIndex].title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 27.sp,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.black,
                                      height: 1.18,
                                    ),
                                  ),
                                  // Previous title style:
                                  // Text(
                                  //   reels[_currentIndex].title,
                                  //   maxLines: 2,
                                  //   overflow: TextOverflow.ellipsis,
                                  //   textAlign: TextAlign.center,
                                  //   style: TextStyle(
                                  //     fontSize: 24.sp,
                                  //     fontWeight: FontWeight.w700,
                                  //     color: Colors.black,
                                  //     height: 1.18,
                                  //     shadows: kReelSubtitleWhiteOutline,
                                  //   ),
                                  // ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Empty state when category has no reels ────────────────────────────────────

class _EmptyReelsView extends StatelessWidget {
  const _EmptyReelsView({required this.activeCategory});

  final String activeCategory;

  @override
  Widget build(BuildContext context) {
    // Show "All" if category is empty
    final categoryLabel = activeCategory.isEmpty ? 'All' : activeCategory;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 32.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: 28.w, vertical: 32.h),
              decoration: BoxDecoration(
                color: context.themeSurface,
                borderRadius: BorderRadius.circular(24.r),
                border: Border.all(color: context.themeOutline, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: context.themeFg.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72.w,
                    height: 72.w,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.video_library_rounded,
                      size: 36.sp,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(height: 20.h),
                  Text(
                    'No reels yet',
                    style: GoogleFonts.outfit(
                      fontSize: 20.sp,
                      fontWeight: FontWeight.w700,
                      color: context.themeFg,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'No reels in $categoryLabel.\nTry another category or pull down to refresh.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.sp,
                      height: 1.45,
                      color: context.themeMutedFg,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Reel card with real video player ────────────────────────────────────────

class _ReelCard extends StatefulWidget {
  const _ReelCard({
    super.key,
    required this.videoUrl,
    required this.thumbUrl,
    this.script,
    required this.isBoosted,
    required this.isActive,
    required this.shouldPrepare,
    required this.routeVisible,
    required this.isMuted,
    required this.onToggleMute,
    required this.reelId,
    required this.title,
    required this.seller,
    required this.location,
    required this.price,
    required this.time,
    required this.likes,
    required this.comments,
    required this.shares,
    required this.saves,
    required this.isLiked,
    required this.isSaved,
    this.shareLoading = false,
    this.recreateLoading = false,
    this.preloadedController,
    this.preloadedVideoUrl,
    this.onPreloadConsumed,
    required this.onLike,
    required this.onSave,
    required this.onRecreate,
    required this.onShare,
    required this.onReport,
    required this.onOpenListing,
    this.onSellerTap,
  });

  final String videoUrl;

  /// `reel_thumb` from API (resolved); shown until video is ready.
  final String thumbUrl;

  /// TTS alignment JSON when get-reels sends non-empty `script`.
  final String? script;
  final bool isBoosted;
  final bool isActive;
  final bool shouldPrepare;

  /// Home feed route is on top (not covered by listing / chat).
  final bool routeVisible;
  final bool isMuted;
  final VoidCallback onToggleMute;
  final int reelId;
  final String title, seller, location, price, time;
  final int likes, comments, shares, saves;
  final bool isLiked, isSaved;
  final bool shareLoading;
  final bool recreateLoading;
  final VideoPlayerController? preloadedController;
  final String? preloadedVideoUrl;

  /// First reel adopted [preloadedController]; parent clears refs (no dispose).
  final VoidCallback? onPreloadConsumed;
  final VoidCallback onLike, onSave, onRecreate, onShare, onOpenListing;
  final VoidCallback onReport;
  final VoidCallback? onSellerTap;

  @override
  State<_ReelCard> createState() => _ReelCardState();
}

class _ReelCardState extends State<_ReelCard> {
  static bool _fallbackSnackShown = false;
  VideoPlayerController? _ctrl;
  bool _initialized = false;

  /// When true, video init was given up — show backend thumbnail only (no error UI).
  bool _posterOnly = false;
  double _progress = 0;
  bool _adoptedPreloaded = false;
  bool _pausedByTap = false;
  bool _isSeeking = false;
  final ValueNotifier<bool> _isBuffering = ValueNotifier(false);
  final ValueNotifier<double> _progressNotifier = ValueNotifier(0);


  bool get _shouldBePlaying =>
      widget.isActive && widget.routeVisible && !_pausedByTap;

  void _logPlayback(String message) {
    debugPrint(
      '[ReelPlayback][id=${widget.reelId}] $message '
      '(active=${widget.isActive}, routeVisible=${widget.routeVisible}, '
      'pausedByTap=$_pausedByTap, muted=${widget.isMuted})',
    );
  }

  @override
  void initState() {
    super.initState();
    if (!widget.shouldPrepare) {
      return;
    }
    if (widget.preloadedController != null &&
        widget.preloadedVideoUrl != null &&
        widget.preloadedVideoUrl == widget.videoUrl) {
      _ctrl = widget.preloadedController!;
      _ctrl!.setLooping(true);
      _ctrl!.setVolume(widget.isMuted ? 0 : 1);
      _ctrl!.addListener(_onVideoUpdate);
      _initialized = true;
      _adoptedPreloaded = true;
      if (widget.onPreloadConsumed != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onPreloadConsumed?.call();
        });
      }
      _applyPlaybackState();
    } else {
      _initVideo();
    }
  }

  Widget _posterLayer() {
    if (widget.thumbUrl.isEmpty) {
      return const ColoredBox(color: Colors.black);
    }
    return CachedNetworkImage(
      imageUrl: widget.thumbUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (context, url) => ColoredBox(
        color: Colors.black,
        child: Center(
          child: SizedBox(
            width: 28.w,
            height: 28.w,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      ),
      errorWidget: (context, url, error) =>
          const ColoredBox(color: Colors.black),
    );
  }

  Future<void> _initVideo() async {
    if (!widget.shouldPrepare) return;
    if (widget.videoUrl.trim().isEmpty) {
      if (mounted) setState(() => _posterOnly = true);
      return;
    }
    VideoPlayerController? createdCtrl;
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          debugPrint(
            '[HomeReelCard][id=${widget.reelId}] ${attempt == 0 ? "cache-proxy" : "direct"} attempt',
          );
          createdCtrl = attempt == 0
              ? await reelVideoController(widget.videoUrl)
              : await reelVideoControllerDirect(widget.videoUrl);
          if (createdCtrl == null) continue;
          await createdCtrl.initialize().timeout(
            const Duration(seconds: 90),
            onTimeout: () {
              createdCtrl?.dispose();
              throw Exception('Video load timeout');
            },
          );
          await waitForNonZeroVideoSize(createdCtrl);
          debugPrint(
            '[HomeReelCard][id=${widget.reelId}] ${attempt == 0 ? "cache-proxy" : "direct"} success',
          );
          if (attempt == 1) {
            _showDirectFallbackSnackOnce();
          }
          break;
        } catch (_) {
          await createdCtrl?.dispose();
          createdCtrl = null;
        }
      }
      if (createdCtrl == null) {
        if (mounted) setState(() => _posterOnly = true);
        return;
      }
      if (!mounted || _adoptedPreloaded) {
        createdCtrl.dispose();
        return;
      }
      _ctrl = createdCtrl;
      createdCtrl = null;
      _ctrl!.setLooping(true);
      await _ctrl!.setVolume(widget.isMuted ? 0 : 1);
      _ctrl!.addListener(_onVideoUpdate);
      if (mounted) setState(() => _initialized = true);
      _applyPlaybackState();
    } catch (_) {
      await createdCtrl?.dispose();
      if (mounted && !_adoptedPreloaded) setState(() => _posterOnly = true);
    }
  }

  void _showDirectFallbackSnackOnce() {
    if (_fallbackSnackShown || !mounted) return;
    _fallbackSnackShown = true;
    assert(() {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Playback fallback: using direct stream'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      return true;
    }());
  }

  void _onVideoUpdate() {
    if (!mounted || !_initialized || _ctrl == null) return;
    // Buffering state — update notifier directly, no setState needed.
    _isBuffering.value = _ctrl!.value.isBuffering;

    final dur = _ctrl!.value.duration.inMilliseconds;
    final pos = _ctrl!.value.position.inMilliseconds;
    var needFrame = false;
    if (dur > 0 && !_isSeeking) {
      final p = (pos / dur).clamp(0.0, 1.0);
      if ((p - _progress).abs() > 0.002) {
        _progress = p;
        _progressNotifier.value = p;
        needFrame = true;
      }
    }
    if (needFrame) setState(() {});
  }

  void _applyPlaybackState() {
    if (!_initialized || _ctrl == null) return;
    if (_shouldBePlaying) {
      if (!_ctrl!.value.isPlaying) {
        _logPlayback('play requested');
        _ctrl!.play();
      }
      return;
    }
    if (_ctrl!.value.isPlaying) {
      _logPlayback('pause requested');
      _ctrl!.pause();
    }
  }

  /// Releases the player and its hardware decoder.
  ///
  /// The device exposes only a few concurrent video decoders (this app was
  /// holding 4: three prepared feed cards plus the preloaded one), and Android
  /// refuses a new one when none can be reclaimed.
  void _releaseController(String reason) {
    final c = _ctrl;
    if (c != null) {
      if (_initialized) c.removeListener(_onVideoUpdate);
      c.pause();
      c.dispose();
    }
    _ctrl = null;
    _initialized = false;
    _progress = 0;
    _pausedByTap = false;
    _isBuffering.value = false;
    _adoptedPreloaded = false;
    _posterOnly = false;
    _logPlayback('disposed ($reason)');
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(_ReelCard old) {
    super.didUpdateWidget(old);
    if (old.shouldPrepare != widget.shouldPrepare) {
      if (!widget.shouldPrepare) {
        _releaseController('outside prepare window');
        return;
      } else if (_ctrl == null && !_initialized) {
        _logPlayback('enter prepare window -> init');
        _initVideo();
        return;
      }
    }

    if (!_initialized &&
        widget.preloadedController != null &&
        widget.preloadedVideoUrl == widget.videoUrl &&
        old.preloadedController != widget.preloadedController) {
      _adoptedPreloaded = true;
      _ctrl = widget.preloadedController!;
      _ctrl!.setLooping(true);
      _ctrl!.addListener(_onVideoUpdate);
      if (mounted) setState(() => _initialized = true);
      if (widget.onPreloadConsumed != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onPreloadConsumed?.call();
        });
      }
      _applyPlaybackState();
      return;
    }
    if (!_initialized || _ctrl == null) return;
    if (old.isMuted != widget.isMuted) {
      _logPlayback('volume changed -> ${widget.isMuted ? 'muted' : 'unmuted'}');
      _ctrl!.setVolume(widget.isMuted ? 0 : 1);
    }

    if (old.isActive != widget.isActive) {
      _logPlayback('isActive changed ${old.isActive} -> ${widget.isActive}');
      if (widget.isActive) {
        _applyPlaybackState();
      } else {
        _logPlayback('inactive reel pause + seekToStart');
        _ctrl!.pause();
        _ctrl!.seekTo(Duration.zero);
        _pausedByTap = false;
      }
      return;
    }

    if (old.routeVisible != widget.routeVisible) {
      _logPlayback(
        'routeVisible changed ${old.routeVisible} -> ${widget.routeVisible}',
      );
      if (!widget.routeVisible) {
        // Covered by another route: hand the decoder back rather than just
        // pausing, so the screen on top can start its own player.
        _releaseController('route hidden');
        return;
      }
      if (widget.shouldPrepare && _ctrl == null && !_initialized) {
        _logPlayback('route visible again -> re-init');
        _initVideo();
        return;
      }
      _applyPlaybackState();
    }
  }

  @override
  void dispose() {
    _isBuffering.dispose();
    _progressNotifier.dispose();
    final c = _ctrl;
    if (c != null) {
      if (_initialized) c.removeListener(_onVideoUpdate);
      c.dispose();
      _ctrl = null;
    }
    super.dispose();
  }

  void _togglePlayPause() {
    if (!_initialized || _ctrl == null) return;
    if (!widget.isActive || !widget.routeVisible) return;
    if (_isSeeking) return; // ignore taps while seek-dragging
    if (_ctrl!.value.isPlaying) {
      _pausedByTap = true;
      _logPlayback('user tap -> pause');
      _ctrl!.pause();
    } else {
      _pausedByTap = false;
      _logPlayback('user tap -> play');
      _ctrl!.play();
    }
    setState(() {});
    _applyPlaybackState();
  }

  String _fmtDur(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// Called while the user drags the progress bar.
  void _onSeekUpdate(double fraction, double barWidth) {
    if (!_initialized || _ctrl == null) return;
    final clamped = fraction.clamp(0.0, 1.0);
    _progressNotifier.value = clamped;
    _progress = clamped;
  }

  /// Called when the user lifts their finger after dragging.
  Future<void> _onSeekEnd(double fraction) async {
    if (!_initialized || _ctrl == null) return;
    final dur = _ctrl!.value.duration;
    if (dur.inMilliseconds <= 0) return;
    final target = Duration(
      milliseconds: (fraction.clamp(0.0, 1.0) * dur.inMilliseconds).round(),
    );
    await _ctrl!.seekTo(target);
    if (mounted) {
      setState(() => _isSeeking = false);
      _applyPlaybackState();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reelVideoSize = (_initialized && _ctrl != null)
        ? videoLayoutSizeOrPortraitFallback(_ctrl!.value)
        : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        // ── Video layer (single tap toggles pause/play) ──
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePlayPause,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: _posterLayer()),
              if (reelVideoSize != null)
                Positioned.fill(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: reelVideoSize.width,
                      height: reelVideoSize.height,
                      child: VideoPlayer(_ctrl!),
                    ),
                  ),
                ),
              // Init loading — video not yet initialized.
              if (!_initialized && !_posterOnly)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.35),
                    child: Center(
                      child: SizedBox(
                        width: 36.w,
                        height: 36.w,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
              // Mid-video buffering — only the spinner rebuilds, not the whole card.
              ValueListenableBuilder<bool>(
                valueListenable: _isBuffering,
                builder: (_, buffering, __) {
                  if (!buffering || !_initialized || _pausedByTap) {
                    return const SizedBox.shrink();
                  }
                  return Positioned.fill(
                    child: Center(
                      child: SizedBox(
                        width: 36.w,
                        height: 36.w,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),

        // ── Dark gradient overlay ────────────────────────────────────
        IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.4, 0.75, 1.0],
                colors: [
                  Colors.black.withValues(alpha: 0.55),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.45),
                  Colors.black.withValues(alpha: 0.85),
                ],
              ),
            ),
          ),
        ),

        // ── Right action buttons ─────────────────────────────────────
        Positioned(
          right: 12.w,
          bottom: 56.h,
          child: Column(
            children: [
              _RightAction(
                icon: widget.isMuted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                count: widget.isMuted ? 'Muted' : 'Sound',
                isActive: !widget.isMuted,
                activeColor: AppColors.primary,
                onTap: widget.onToggleMute,
              ),
              SizedBox(height: 16.h),
              _RightAction(
                icon: Icons.info_outline_rounded,
                count: 'Info',
                onTap: widget.onOpenListing,
              ),
              SizedBox(height: 16.h),
              _RightAction(
                icon: Icons.favorite_border,
                filledIcon: Icons.favorite,
                count: _formatCount(widget.likes),
                isActive: widget.isLiked,
                activeColor: AppColors.destructive,
                onTap: widget.onLike,
              ),
              // SizedBox(height: 16.h),
              // _RightAction(
              //   icon: Icons.chat_bubble_outline_rounded,
              //   count: _formatCount(widget.comments),
              //   onTap: () => Get.to(() => ChatListScreen()),
              // ),
              SizedBox(height: 16.h),
              _RightAction(
                icon: Icons.share_rounded,
                loading: widget.shareLoading,
                onTap: widget.onShare,
              ),
              SizedBox(height: 16.h),
              _RightAction(
                icon: Icons.bookmark_border_rounded,
                filledIcon: Icons.bookmark_rounded,
                isActive: widget.isSaved,
                activeColor: AppColors.primary,
                onTap: widget.onSave,
              ),
              SizedBox(height: 16.h),
              _RecreateHighlightAction(
                loading: widget.recreateLoading,
                onTap: widget.onRecreate,
              ),
              SizedBox(height: 16.h),
              _RightAction(
                icon: Icons.flag_outlined,
                count: 'Report',
                onTap: widget.onReport,
              ),
            ],
          ),
        ),

        // ── Bottom info ──────────────────────────────────────────────
        Positioned(
          left: 16.w,
          right: 80.w,
          bottom: 16.h,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (widget.onSellerTap != null)
                    GestureDetector(
                      onTap: widget.onSellerTap,
                      behavior: HitTestBehavior.opaque,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '@${widget.seller.replaceAll(' ', '').toLowerCase()}',
                            style: GoogleFonts.spaceGrotesk(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          if (widget.isBoosted) ...[
                            SizedBox(width: 6.w),
                            Icon(
                              Icons.verified_rounded,
                              size: 16.sp,
                              color: AppColors.primary,
                            ),
                          ],
                        ],
                      ),
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '@${widget.seller.replaceAll(' ', '').toLowerCase()}',
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        if (widget.isBoosted) ...[
                          SizedBox(width: 6.w),
                          Icon(
                            Icons.verified_rounded,
                            size: 16.sp,
                            color: AppColors.primary,
                          ),
                        ],
                      ],
                    ),
                  SizedBox(width: 8.w),
                  Icon(
                    Icons.access_time_rounded,
                    size: 12.sp,
                    color: Colors.white54,
                  ),
                  SizedBox(width: 4.w),
                  Text(
                    widget.time,
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: 10.sp,
                      color: Colors.white54,
                    ),
                  ),
                ],
              ),
              // Reel title shown below category bar on home (see overlay Column).
              // SizedBox(height: 6.h),
              // Text(
              //   widget.title,
              //   style: GoogleFonts.outfit(
              //     fontSize: 20.sp,
              //     fontWeight: FontWeight.w800,
              //     color: Colors.white,
              //   ),
              // ),
              if (hasListingPriceText(widget.price))
                Text(
                  widget.price,
                  style: GoogleFonts.outfit(
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
            ],
          ),
        ),

        // ── Video progress bar (seekable) ────────────────────────────
        Positioned(
          bottom: 0.h,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: _progressNotifier,
            builder: (context, progress, _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Duration label
                  if (_initialized && _ctrl != null)
                    Padding(
                      padding: EdgeInsets.only(right: 16.w, bottom: 4.h),
                      child: Text(
                        () {
                          final dur = _ctrl!.value.duration;
                          final pos = Duration(
                            milliseconds:
                                (progress * dur.inMilliseconds).round(),
                          );
                          return _fmtDur(pos);
                        }(),
                        style: TextStyle(
                          fontSize: 10.sp,
                          color: Colors.white60,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  // Seekable progress track — tall touch area, thin visual bar
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final barWidth = constraints.maxWidth;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: (_initialized && _ctrl != null)
                            ? (details) {
                                setState(() => _isSeeking = true);
                                if (!_pausedByTap) _ctrl!.pause();
                              }
                            : null,
                        onHorizontalDragUpdate:
                            (_initialized && _ctrl != null)
                                ? (details) {
                                    final fraction =
                                        (details.localPosition.dx / barWidth)
                                            .clamp(0.0, 1.0);
                                    _onSeekUpdate(fraction, barWidth);
                                  }
                                : null,
                        onHorizontalDragEnd: (_initialized && _ctrl != null)
                            ? (details) {
                                _onSeekEnd(_progressNotifier.value);
                              }
                            : null,
                        onTapDown: (_initialized && _ctrl != null)
                            ? (details) {
                                final fraction =
                                    (details.localPosition.dx / barWidth)
                                        .clamp(0.0, 1.0);
                                setState(() => _isSeeking = true);
                                if (!_pausedByTap) _ctrl!.pause();
                                _onSeekUpdate(fraction, barWidth);
                                _onSeekEnd(fraction);
                              }
                            : null,
                        child: SizedBox(
                          // 28px touch target, 3px visual bar at bottom
                          height: 28.h,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: SizedBox(
                              height: 3,
                              child: LinearProgressIndicator(
                                value: progress,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation(
                                  AppColors.primary,
                                ),
                                minHeight: 3,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// ─── Right action button ──────────────────────────────────────────────────────

class _RecreateHighlightAction extends StatefulWidget {
  const _RecreateHighlightAction({
    required this.loading,
    required this.onTap,
  });

  final bool loading;
  final VoidCallback onTap;

  @override
  State<_RecreateHighlightAction> createState() =>
      _RecreateHighlightActionState();
}

class _RecreateHighlightActionState extends State<_RecreateHighlightAction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _pulse = Tween<double>(begin: 1.0, end: 1.12).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.loading ? null : widget.onTap,
      child: Column(
        children: [
          AnimatedBuilder(
                animation: _pulse,
                builder: (context, child) {
                  return Transform.scale(
                    scale: widget.loading ? 1.0 : _pulse.value,
                    child: child,
                  );
                },
                child: Container(
                  width: 44.w,
                  height: 44.w,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppColors.primaryGradientStart,
                        Color(0xFFFF8A4C),
                      ],
                    ),
                    border: Border.all(
                      color: AppColors.primaryForeground.withValues(alpha: 0.85),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.55),
                        blurRadius: 14,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: widget.loading
                      ? Center(
                          child: SizedBox(
                            width: 18.w,
                            height: 18.w,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primaryForeground,
                            ),
                          ),
                        )
                      : Icon(
                          Icons.auto_fix_high_rounded,
                          size: 20.sp,
                          color: AppColors.primaryForeground,
                        ),
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                'Recreate',
                style: GoogleFonts.spaceGrotesk(
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                  shadows: const [
                    Shadow(blurRadius: 6, color: Colors.black54),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _RightAction extends StatelessWidget {
  const _RightAction({
    this.icon,
    this.filledIcon,
    this.count,
    this.isActive = false,
    this.activeColor,
    this.loading = false,
    required this.onTap,
  });

  final IconData? icon;
  final IconData? filledIcon;
  final String? count;
  final bool isActive;
  final Color? activeColor;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: loading ? null : onTap,
      child: Column(
        children: [
          Container(
            width: 40.w,
            height: 40.w,
            decoration: BoxDecoration(
              color: AppColors.primaryForeground.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: loading
                ? Center(
                    child: SizedBox(
                      width: 18.w,
                      height: 18.w,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primaryForeground,
                      ),
                    ),
                  )
                : Icon(
                    isActive && filledIcon != null ? filledIcon! : icon!,
                    size: 18.sp,
                    color: isActive && activeColor != null
                        ? activeColor!
                        : AppColors.primaryForeground,
                  ),
          ),
          if (count != null) ...[
            SizedBox(height: 4.h),
            Text(
              count!,
              style: GoogleFonts.spaceGrotesk(
                fontSize: 10.sp,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryForeground,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
