import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../models/reel_model.dart';
import '../services/api_service.dart';
import '../utils/home_navigation.dart';
import '../utils/listing_display.dart';
import 'listing_detail_screen.dart';

/// Lists reels for one seller (`GET /reel/get-user-reels`).
class UserReelsScreen extends StatefulWidget {
  const UserReelsScreen({
    super.key,
    required this.userId,
    this.sellerDisplayName = '',
  });

  final String userId;
  final String sellerDisplayName;

  @override
  State<UserReelsScreen> createState() => _UserReelsScreenState();
}

class _UserReelsScreenState extends State<UserReelsScreen> {
  static const int _limit = 10;

  final ScrollController _scroll = ScrollController();
  final List<ReelModel> _items = [];
  int _page = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(reset: true);
    });
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore || !_hasMore) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 240) {
      _load();
    }
  }

  Future<void> _load({bool reset = false}) async {
    final uid = widget.userId.trim();
    if (uid.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Invalid user';
        });
      }
      return;
    }

    if (reset) {
      if (_loadingMore) return;
      setState(() {
        _loading = true;
        _error = null;
        _items.clear();
        _page = 0;
        _hasMore = true;
      });
    } else {
      if (_loading || _loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }

    final nextPage = reset ? 1 : _page + 1;

    try {
      final res = await ApiService.getUserReels(
        uid,
        page: nextPage,
        limit: _limit,
      );
      if (!mounted) return;

      final pag = res.pagination;
      var hasMore = false;
      if (pag != null) {
        hasMore = pag.hasMore;
      } else {
        hasMore = res.reels.length >= _limit;
      }
      if (res.reels.isEmpty) hasMore = false;

      setState(() {
        if (reset) {
          _items
            ..clear()
            ..addAll(res.reels);
        } else {
          _items.addAll(res.reels);
        }
        _page = nextPage;
        _hasMore = hasMore;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.sellerDisplayName.trim().isEmpty
        ? 'Listings'
        : widget.sellerDisplayName.trim();

    return PopScope(
      // Android's Back goes Home (handler below); the iOS edge swipe
      // pops back to the previous screen like every iPhone app.
      canPop: Platform.isIOS && Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        goToHomeDashboard();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          leading: IconButton(
            onPressed: goToHomeDashboard,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(title),
          backgroundColor: Theme.of(context).appBarTheme.backgroundColor,
          foregroundColor: Theme.of(context).appBarTheme.foregroundColor,
        ),
        body: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () => _load(reset: true),
          child: _buildBody(context, title),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, String title) {
    if (_loading && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: 120.h),
          Center(
            child: SizedBox(
              width: 28.w,
              height: 28.w,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      );
    }

    if (_error != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(24.w),
        children: [
          SizedBox(height: 80.h),
          Text(
            _error!,
            style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
          ),
          SizedBox(height: 16.h),
          TextButton(
            onPressed: () => _load(reset: true),
            child: const Text('Retry'),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(24.w),
        children: [
          SizedBox(height: 80.h),
          Text(
            'No listings from $title yet.',
            style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
          ),
        ],
      );
    }

    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 24.h),
      itemCount: _items.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _items.length) {
          return Padding(
            padding: EdgeInsets.symmetric(vertical: 16.h),
            child: Center(
              child: SizedBox(
                width: 24.w,
                height: 24.w,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              ),
            ),
          );
        }
        final r = _items[i];
        final thumb = r.reelThumb ?? '';
        final priceLabel = formatReelPriceForDisplay(r.price);
        final showLoc = hasListingLocationText(r.location);
        final videoUrl = r.videoUrl;

        return Padding(
          padding: EdgeInsets.only(bottom: 12.h),
          child: Material(
            color: context.themeSurface,
            borderRadius: BorderRadius.circular(16.r),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ListingDetailScreen(
                      id: r.id,
                      videoUrl: videoUrl,
                      thumbnailUrl: thumb.isEmpty ? null : thumb,
                      title: r.reelTitle,
                      location: showLoc ? r.location : null,
                      price: priceLabel.isEmpty ? null : priceLabel,
                      seller: r.seller ?? r.fullName,
                      time: r.createdDate,
                      sellerUserId:
                          r.userId.isEmpty ? null : r.userId,
                    ),
                  ),
                );
              },
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16.r),
                  border: Border.all(color: context.themeOutline, width: 1),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96.w,
                      height: 84.h,
                      child: thumb.isEmpty
                          ? ColoredBox(color: context.themeOutline)
                          : CachedNetworkImage(
                              imageUrl: thumb,
                              fit: BoxFit.cover,
                              fadeInDuration: Duration.zero,
                              fadeOutDuration: Duration.zero,
                              placeholder: (_, __) => ColoredBox(
                                color: context.themeOutline,
                              ),
                              errorWidget: (_, __, ___) => ColoredBox(
                                color: context.themeOutline,
                              ),
                            ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.all(10.w),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.reelTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w700,
                                color: context.themeFg,
                              ),
                            ),
                            if (showLoc) ...[
                              SizedBox(height: 4.h),
                              Text(
                                r.location,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.sp,
                                  color: context.themeMutedFg,
                                ),
                              ),
                            ],
                            if (priceLabel.isNotEmpty) ...[
                              SizedBox(height: 4.h),
                              Text(
                                priceLabel,
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
