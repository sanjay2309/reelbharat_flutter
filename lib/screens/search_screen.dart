import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../widgets/home_bottom_nav.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../models/category_model.dart';
import '../models/reel_model.dart';
import '../models/state_model.dart';
import '../services/api_service.dart';
import '../services/blocked_users_service.dart';
import '../utils/categories_with_all.dart';
import '../utils/google_places_geo_utils.dart';
import '../utils/listing_display.dart';
import '../widgets/area_places_autocomplete_field.dart';
import 'dashboard_screen.dart';
import 'listing_detail_screen.dart';

const String _kRecentSearchesKey = 'recent_searches_v1';
const int _kRecentSearchesMax = 10;
const int _kPopularPageSize = 10;
const int _kSearchPageSize = 20;

/// When API `category_icon` is empty: pick icon + gradient from category name (keywords + stable hash fallback).
({IconData icon, List<Color> colors}) _categoryStyle(String name) {
  final n = name.trim().toLowerCase();
  if (n.isEmpty) {
    return (
      icon: Icons.category_rounded,
      colors: const [Color(0xFF64748B), Color(0xFF94A3B8)],
    );
  }

  // Real estate / property
  if (n.contains('real') ||
      n.contains('estate') ||
      n.contains('property') ||
      n.contains('flat') ||
      n.contains('apartment') ||
      n.contains('land') ||
      n.contains('plot') ||
      n.contains('rental') ||
      n.contains('lease')) {
    return (
      icon: Icons.home_work_rounded,
      colors: const [Color(0xFFF97316), Color(0xFFFBBF24)],
    );
  }
  // Business
  if (n.contains('business') ||
      n.contains('office') ||
      n.contains('startup') ||
      n.contains('corporate')) {
    return (
      icon: Icons.business_center_rounded,
      colors: const [Color(0xFF3B82F6), Color(0xFF22D3EE)],
    );
  }
  // Gadgets / electronics
  if (n.contains('gadget') ||
      n.contains('electronic') ||
      n.contains('mobile') ||
      n.contains('phone') ||
      n.contains('laptop') ||
      n.contains('computer') ||
      n.contains('tech')) {
    return (
      icon: Icons.devices_rounded,
      colors: const [Color(0xFFA855F7), Color(0xFFF472B6)],
    );
  }
  // Vehicles
  if (n.contains('vehicle') ||
      n.contains('car') ||
      n.contains('bike') ||
      n.contains('auto') ||
      n.contains('motor') ||
      n.contains('scooter') ||
      n.contains('truck')) {
    return (
      icon: Icons.directions_car_rounded,
      colors: const [Color(0xFF10B981), Color(0xFF2DD4BF)],
    );
  }
  // Services
  if (n.contains('service') ||
      n.contains('repair') ||
      n.contains('plumb') ||
      n.contains('electric')) {
    return (
      icon: Icons.build_rounded,
      colors: const [Color(0xFFF43F5E), Color(0xFFFB923C)],
    );
  }
  // Shops / retail
  if (n.contains('shop') ||
      n.contains('store') ||
      n.contains('mall') ||
      n.contains('market') ||
      n.contains('retail')) {
    return (
      icon: Icons.storefront_rounded,
      colors: const [Color(0xFF6366F1), Color(0xFF22C55E)],
    );
  }
  // Fashion / apparel
  if (n.contains('fashion') ||
      n.contains('cloth') ||
      n.contains('wear') ||
      n.contains('apparel') ||
      n.contains('dress') ||
      n.contains('jewel') ||
      n.contains('style')) {
    return (
      icon: Icons.checkroom_rounded,
      colors: const [Color(0xFFEC4899), Color(0xFFF472B6)],
    );
  }
  // Food
  if (n.contains('food') ||
      n.contains('restaurant') ||
      n.contains('cafe') ||
      n.contains('kitchen') ||
      n.contains('catering')) {
    return (
      icon: Icons.restaurant_rounded,
      colors: const [Color(0xFFEF4444), Color(0xFFF97316)],
    );
  }
  // Health / beauty
  if (n.contains('health') ||
      n.contains('beauty') ||
      n.contains('spa') ||
      n.contains('salon') ||
      n.contains('medical')) {
    return (
      icon: Icons.spa_rounded,
      colors: const [Color(0xFF14B8A6), Color(0xFF22D3EE)],
    );
  }
  // Education / jobs
  if (n.contains('education') ||
      n.contains('school') ||
      n.contains('course') ||
      n.contains('job') ||
      n.contains('career') ||
      n.contains('tuition')) {
    return (
      icon: Icons.school_rounded,
      colors: const [Color(0xFF3B82F6), Color(0xFF818CF8)],
    );
  }
  // Travel / events
  if (n.contains('travel') ||
      n.contains('tour') ||
      n.contains('flight') ||
      n.contains('event') ||
      n.contains('wedding') ||
      n.contains('party')) {
    return (
      icon: Icons.flight_takeoff_rounded,
      colors: const [Color(0xFF0EA5E9), Color(0xFF38BDF8)],
    );
  }
  // Sports / fitness
  if (n.contains('sport') ||
      n.contains('fitness') ||
      n.contains('gym') ||
      n.contains('yoga')) {
    return (
      icon: Icons.fitness_center_rounded,
      colors: const [Color(0xFF22C55E), Color(0xFF84CC16)],
    );
  }
  // Pets
  if (n.contains('pet') ||
      n.contains('dog') ||
      n.contains('cat') ||
      n.contains('animal')) {
    return (
      icon: Icons.pets_rounded,
      colors: const [Color(0xFFF59E0B), Color(0xFFFBBF24)],
    );
  }
  // Art / photo / music
  if (n.contains('art') ||
      n.contains('music') ||
      n.contains('photo') ||
      n.contains('camera') ||
      n.contains('studio')) {
    return (
      icon: Icons.palette_rounded,
      colors: const [Color(0xFFF97316), Color(0xFFFBBF24)],
    );
  }
  // Name is exactly "new" (common placeholder category)
  if (n == 'new') {
    return (
      icon: Icons.auto_awesome_rounded,
      colors: const [Color(0xFF8B5CF6), Color(0xFFA78BFA)],
    );
  }

  // Unknown name: same string always maps to same icon+colors
  var h = 5381;
  for (final u in n.codeUnits) {
    h = ((h << 5) + h) + u;
  }
  const icons = <IconData>[
    Icons.category_rounded,
    Icons.label_important_rounded,
    Icons.inventory_2_rounded,
    Icons.local_offer_rounded,
    Icons.lightbulb_rounded,
    Icons.explore_rounded,
    Icons.workspace_premium_rounded,
    Icons.emoji_objects_rounded,
    Icons.bookmark_rounded,
    Icons.star_rounded,
  ];
  const palettes = <List<Color>>[
    [Color(0xFF64748B), Color(0xFF94A3B8)],
    [Color(0xFF0EA5E9), Color(0xFF38BDF8)],
    [Color(0xFF8B5CF6), Color(0xFFA78BFA)],
    [Color(0xFFEC4899), Color(0xFFF472B6)],
    [Color(0xFF14B8A6), Color(0xFF2DD4BF)],
    [Color(0xFFF59E0B), Color(0xFFFBBF24)],
    [Color(0xFF6366F1), Color(0xFF818CF8)],
    [Color(0xFF10B981), Color(0xFF34D399)],
    [Color(0xFFF43F5E), Color(0xFFFB7185)],
    [Color(0xFF3B82F6), Color(0xFF60A5FA)],
  ];
  final i = h.abs() % icons.length;
  return (icon: icons[i], colors: palettes[i]);
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    this.embedInDashboard = false,
    this.onSwitchTab,
  });

  final bool embedInDashboard;
  final ValueChanged<int>? onSwitchTab;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with TickerProviderStateMixin {
  final _queryController = TextEditingController();
  late AnimationController _enterCtrl;

  List<String> _recent = const [];
  bool _loadingPopular = false;
  String _popularError = '';
  List<({String reelId, String title})> _trendingNow = const [];
  List<({String reelId, String title, String videoUrl, String imageUrl})>
  _popularNearMe = const [];

  bool _searching = false;
  List<ReelModel> _searchResults = const [];

  /// Search results as shown: reels from blocked accounts are filtered out
  /// (App Store Review Guideline 1.2). Filtering here rather than at fetch
  /// means an unblock restores results without a refetch.
  ///
  /// The "popular near me" strip cannot be filtered this way — its API tuple
  /// carries no `user_id`. Add one server-side to close that gap.
  List<ReelModel> get _visibleSearchResults => _searchResults
      .where((r) => !BlockedUsersService.instance.isBlocked(r.userId))
      .toList(growable: false);


  int _popularPage = 1;
  bool _popularHasMore = true;
  bool _loadingMorePopular = false;

  int _searchPage = 1;
  bool _searchHasMore = true;
  bool _loadingMoreSearch = false;

  late final ScrollController _mainScrollController;

  // Filters: state / city names (from get-states / get-cities); category = id from API
  String _filterState = '';
  String _filterCity = '';
  String _filterArea = '';
  String _filterCategoryId = '';

  @override
  void initState() {
    super.initState();
    _mainScrollController = ScrollController()..addListener(_onMainScroll);
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
    _queryController.addListener(_onQueryChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPopular());
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRecent());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cp = context.read<CategoriesProvider>();
      cp.loadCategories().then((_) {
        if (!mounted) return;
        _loadPopular();
        final q = _queryController.text.trim();
        if (q.isNotEmpty || _hasAnyFilters) {
          _runSearch(q);
        }
      });
    });
  }

  @override
  void dispose() {
    _mainScrollController.removeListener(_onMainScroll);
    _mainScrollController.dispose();
    _queryController.removeListener(_onQueryChanged);
    _queryController.dispose();
    _enterCtrl.dispose();
    super.dispose();
  }

  void _onMainScroll() {
    if (!_mainScrollController.hasClients) return;
    final pos = _mainScrollController.position;
    if (pos.maxScrollExtent <= 0) return;
    if (pos.pixels < pos.maxScrollExtent - 320) return;

    final showResults =
        _queryController.text.trim().isNotEmpty || _hasAnyFilters;
    if (showResults) {
      unawaited(_runSearch(_queryController.text.trim(), append: true));
    } else {
      unawaited(_loadMorePopular());
    }
  }

  void _onQueryChanged() {
    final q = _queryController.text.trim();
    if (q.isEmpty) {
      // Only location filters trigger filter-only search results.
      if (_hasAnyFilters) {
        _runSearch('');
        return;
      }
      if (mounted) {
        setState(() {
          _searchResults = const [];
          _searching = false;
        });
      }
      return;
    }
    _runSearch(q);
  }

  bool get _hasLocationFilters =>
      _filterState.trim().isNotEmpty ||
      _filterCity.trim().isNotEmpty ||
      _filterArea.trim().isNotEmpty;

  bool get _hasAnyFilters =>
      _hasLocationFilters || _filterCategoryId.isNotEmpty;

  Future<void> _openFilters() async {
    final cp = context.read<CategoriesProvider>();
    if (!cp.loaded) {
      await cp.loadCategories();
    }
    if (!mounted) return;
    final categories = categoriesWithAllFirst(cp.categories);

    final uid = context.read<AuthProvider>().user?.id ?? '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SearchFiltersSheet(
        userId: uid,
        initialStateName: _filterState,
        initialCityName: _filterCity,
        initialAreaName: _filterArea,
        initialCategoryId: _filterCategoryId,
        categories: categories,
        onApply: (stateName, cityName, areaName, cat) {
          if (!mounted) return;
          setState(() {
            _filterState = stateName;
            _filterCity = cityName;
            _filterArea = areaName;
            _filterCategoryId = cat;
          });
          final q = _queryController.text.trim();
          final hasFilters =
              stateName.isNotEmpty ||
              cityName.isNotEmpty ||
              areaName.isNotEmpty ||
              cat.isNotEmpty;
          if (q.isNotEmpty || hasFilters) {
            _runSearch(q);
          }
          _loadPopular();
        },
      ),
    );
  }

  Future<void> _loadRecent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_kRecentSearchesKey) ?? const <String>[];
      if (!mounted) return;
      setState(() => _recent = list.where((e) => e.trim().isNotEmpty).toList());
    } catch (_) {}
  }

  Future<void> _addRecent(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    final lower = q.toLowerCase();
    final next = <String>[
      q,
      ..._recent.where((e) => e.trim().isNotEmpty && e.toLowerCase() != lower),
    ];
    final capped = next.take(_kRecentSearchesMax).toList(growable: false);
    if (mounted) setState(() => _recent = capped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kRecentSearchesKey, capped);
    } catch (_) {}
  }

  Future<void> _clearRecent() async {
    if (mounted) setState(() => _recent = const []);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kRecentSearchesKey);
    } catch (_) {}
  }

  Future<void> _removeRecent(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    final lower = q.toLowerCase();
    final next = _recent
        .where((e) => e.trim().isNotEmpty && e.toLowerCase() != lower)
        .toList(growable: false);
    if (mounted) setState(() => _recent = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (next.isEmpty) {
        await prefs.remove(_kRecentSearchesKey);
      } else {
        await prefs.setStringList(_kRecentSearchesKey, next);
      }
    } catch (_) {}
  }

  Future<void> _commitSearch(String q) async {
    await _addRecent(q);
    if (q.trim().isEmpty) return;
    _queryController.text = q.trim();
    _queryController.selection = TextSelection.collapsed(
      offset: _queryController.text.length,
    );
    _runSearch(q.trim());
  }

  /// Category chip: pass `category_id` to `/get-popular-near-me` via [_loadPopular]; no text search.
  /// Same chip again clears the category filter.
  Future<void> _onCategoryChipTap(CategoryModel cat) async {
    final id = cat.id.trim();
    final name = cat.categoryName.trim();
    final isAll = name == 'All' && id.isEmpty;
    if (isAll) {
      setState(() => _filterCategoryId = '');
    } else {
      if (id.isEmpty) return;
      setState(() {
        _filterCategoryId = _filterCategoryId == id ? '' : id;
      });
    }
    await _loadPopular();
    final q = _queryController.text.trim();
    if (q.isNotEmpty || _hasAnyFilters) {
      _runSearch(q);
    }
  }

  Future<void> _loadPopular() async {
    if (_loadingPopular) return;
    final uid = context.read<AuthProvider>().user?.id ?? '';
    if (uid.isEmpty) return;
    setState(() {
      _loadingPopular = true;
      _popularError = '';
      _popularPage = 1;
      _popularHasMore = true;
    });
    try {
      final res = await ApiService.getPopularNearMe(
        uid,
        categoryId: _filterCategoryId.trim().isEmpty
            ? null
            : _filterCategoryId.trim(),
        state: _filterState.trim().isEmpty ? null : _filterState.trim(),
        city: _filterCity.trim().isEmpty ? null : _filterCity.trim(),
        area: _filterArea.trim().isEmpty ? null : _filterArea.trim(),
        page: 1,
        limit: _kPopularPageSize,
      );
      if (!mounted) return;
      final trending = res.trendingNow.take(_kPopularPageSize).toList();
      final popular = res.popularNearMe.take(_kPopularPageSize).toList();
      setState(() {
        _trendingNow = trending;
        _popularNearMe = popular;
        _popularHasMore = res.popularNearMe.length >= _kPopularPageSize;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _popularError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingPopular = false);
    }
  }

  Future<void> _loadMorePopular() async {
    if (_loadingPopular || _loadingMorePopular || !_popularHasMore) return;
    final uid = context.read<AuthProvider>().user?.id ?? '';
    if (uid.isEmpty) return;
    final nextPage = _popularPage + 1;
    setState(() => _loadingMorePopular = true);
    try {
      final res = await ApiService.getPopularNearMe(
        uid,
        categoryId: _filterCategoryId.trim().isEmpty
            ? null
            : _filterCategoryId.trim(),
        state: _filterState.trim().isEmpty ? null : _filterState.trim(),
        city: _filterCity.trim().isEmpty ? null : _filterCity.trim(),
        area: _filterArea.trim().isEmpty ? null : _filterArea.trim(),
        page: nextPage,
        limit: _kPopularPageSize,
      );
      if (!mounted) return;
      setState(() {
        final newItems = res.popularNearMe.take(_kPopularPageSize).toList();
        if (newItems.isEmpty) {
          _popularHasMore = false;
        } else {
          _popularPage = nextPage;
          _popularNearMe = [..._popularNearMe, ...newItems];
          if (newItems.length < _kPopularPageSize) _popularHasMore = false;
        }
      });
    } finally {
      if (mounted) setState(() => _loadingMorePopular = false);
    }
  }

  Future<void> _runSearch(String q, {bool append = false}) async {
    if (append) {
      if (_searching || _loadingMoreSearch || !_searchHasMore) return;
    } else {
      if (_searching) return;
    }

    final trimmed = q.trim();
    if (!append) {
      _searchPage = 1;
      _searchHasMore = true;
    }

    final filterSnap = (
      _filterState,
      _filterCity,
      _filterArea,
      _filterCategoryId,
    );

    if (append) {
      setState(() => _loadingMoreSearch = true);
    } else {
      setState(() => _searching = true);
    }

    try {
      final requestPage = append ? _searchPage + 1 : 1;
      final res = await ApiService.searchListings(
        trimmed,
        state: _filterState,
        city: _filterCity,
        area: _filterArea,
        categoryId: _filterCategoryId,
        page: requestPage,
        limit: _kSearchPageSize,
      );
      if (!mounted) return;
      if (!append) {
        if (trimmed.isNotEmpty && _queryController.text.trim() != trimmed) {
          return;
        }
        final now = (_filterState, _filterCity, _filterArea, _filterCategoryId);
        if (filterSnap != now) return;
      }

      setState(() {
        if (append) {
          if (res.isEmpty) {
            _searchHasMore = false;
          } else {
            _searchPage = requestPage;
            _searchResults = [..._searchResults, ...res];
            if (res.length < _kSearchPageSize) _searchHasMore = false;
          }
        } else {
          _searchResults = res;
          _searchPage = 1;
          _searchHasMore = res.length >= _kSearchPageSize;
        }
      });
    } finally {
      if (mounted) {
        setState(() {
          if (append) {
            _loadingMoreSearch = false;
          } else {
            _searching = false;
          }
        });
      }
    }
  }

  /// Same branded gradient behind search thumbs (loading, error, or full image) so API images never swap the base look.
  BoxDecoration _searchThumbGradientDecoration() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = context.themeSurface;
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          AppColors.primary.withValues(alpha: isDark ? 0.40 : 0.28),
          AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.09),
          surface,
        ],
        stops: const [0.0, 0.45, 1.0],
      ),
    );
  }

  Widget _networkThumb(String url) {
    final empty = url.trim().isEmpty;
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(decoration: _searchThumbGradientDecoration()),
        if (empty)
          Center(
            child: Icon(
              Icons.image_outlined,
              size: 28.sp,
              color: context.themeMutedFg,
            ),
          )
        else
          CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            placeholder: (_, __) => SizedBox.expand(
              child: Center(
                child: SizedBox(
                  width: 22.w,
                  height: 22.w,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
            errorWidget: (_, __, ___) => SizedBox.expand(
              child: Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  size: 28.sp,
                  color: context.themeMutedFg,
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _onBack() {
    if (widget.embedInDashboard && widget.onSwitchTab != null) {
      widget.onSwitchTab!(0);
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Get.offAll(() => const DashboardScreen(initialIndex: 0));
    }
  }

  Animation<double> _interval(double begin, double end) => CurvedAnimation(
    parent: _enterCtrl,
    curve: Interval(begin, end, curve: Curves.easeOut),
  );

  @override
  Widget build(BuildContext context) {
    final hasQuery = _queryController.text.trim().isNotEmpty;
    final showResultsSection = hasQuery || _hasAnyFilters;
    return PopScope(
      // Pushed on its own it may pop, for iOS's edge swipe (Android's Back
      // then pops just as _onBack would); in the dashboard Back switches tab.
      canPop: !widget.embedInDashboard && Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _onBack();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Center(
            child: MobileLayout(
              child: Column(
                children: [
                  // ── Header: Discover + search bar ──────────────────
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 8.h),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            // Pushed from the feed: Back returns to the feed
                            // where it was (the tab bar rebuilds the
                            // dashboard), and iPhone has no system Back.
                            if (!widget.embedInDashboard) ...[
                              BackButtonApp(onPressed: _onBack),
                              SizedBox(width: 12.w),
                            ],
                            Text(
                              'Search',
                              style: TextStyle(
                                fontSize: 24.sp,
                                fontWeight: FontWeight.w800,
                                color: context.themeFg,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 16.h),
                        // web: bg-secondary rounded-2xl px-4 py-3.5, just a plain Search icon (no icon-box)
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16.w,
                            vertical: 13.h,
                          ),
                          decoration: BoxDecoration(
                            color: context.themeSurface,
                            border: Border.all(
                              color: context.themeOutline,
                              width: 1.w,
                            ),
                            borderRadius: BorderRadius.circular(20.r),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                size: 20.sp,
                                color: context.themeMutedFg,
                              ),
                              SizedBox(width: 10.w),
                              Expanded(
                                child: TextField(
                                  controller: _queryController,
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w500,
                                    color: context.themeFg,
                                  ),
                                  onSubmitted: (v) => _commitSearch(v),
                                  decoration: InputDecoration(
                                    hintText: 'Search anything...',
                                    hintStyle: TextStyle(
                                      color: context.themeMutedFg.withValues(
                                        alpha: 0.6,
                                      ),
                                      fontWeight: FontWeight.w400,
                                      backgroundColor: Colors.transparent,
                                    ),
                                    filled: true,
                                    fillColor: Colors.transparent,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    disabledBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                    isDense: true,
                                    isCollapsed: true,
                                  ),
                                ),
                              ),
                              // Clear X button when text present
                              ValueListenableBuilder(
                                valueListenable: _queryController,
                                builder: (_, v, __) {
                                  if (v.text.isEmpty)
                                    return const SizedBox.shrink();
                                  return GestureDetector(
                                    onTap: () => _queryController.clear(),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 18.sp,
                                      color: context.themeMutedFg,
                                    ),
                                  );
                                },
                              ),
                              SizedBox(width: 10.w),
                              GestureDetector(
                                onTap: _openFilters,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Icon(
                                      Icons.tune_rounded,
                                      size: 20.sp,
                                      color: context.themeMutedFg,
                                    ),
                                    if (_hasAnyFilters)
                                      Positioned(
                                        right: -1,
                                        top: -1,
                                        child: Container(
                                          width: 8.w,
                                          height: 8.w,
                                          decoration: const BoxDecoration(
                                            color: AppColors.primary,
                                            shape: BoxShape.circle,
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

                  // ── Scrollable body ─────────────────────────────────
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _mainScrollController,
                      padding: EdgeInsets.only(bottom: 80.h),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // ── Categories (dynamic from /get-categories) ──
                          if (!hasQuery)
                            FadeTransition(
                              opacity: _interval(0.0, 0.7),
                              child: Consumer<CategoriesProvider>(
                                builder: (_, cp, __) {
                                  final cats = categoriesWithAllFirst(
                                    cp.categories,
                                  );
                                  if (cp.loading && cp.categories.isEmpty) {
                                    return Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 16.w,
                                        vertical: 16.h,
                                      ),
                                      child: Center(
                                        child: SizedBox(
                                          width: 22.w,
                                          height: 22.w,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  if (cats.isEmpty)
                                    return const SizedBox.shrink();

                                  return SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 16.w,
                                      vertical: 16.h,
                                    ),
                                    child: Row(
                                      children: List.generate(cats.length, (i) {
                                        final cat = cats[i];
                                        final catName = cat.categoryName;
                                        final iconUrl =
                                            cat.resolvedCategoryIconUrl;
                                        final s = _categoryStyle(catName);
                                        final isAllChip =
                                            catName.trim() == 'All' &&
                                            cat.id.trim().isEmpty;
                                        final selected = isAllChip
                                            ? _filterCategoryId.isEmpty
                                            : _filterCategoryId == cat.id;
                                        return Padding(
                                          padding: EdgeInsets.only(right: 12.w),
                                          child: GestureDetector(
                                            onTap: () =>
                                                _onCategoryChipTap(cat),
                                            child: Column(
                                              children: [
                                                Container(
                                                  width: 56.w,
                                                  height: 56.w,
                                                  decoration: BoxDecoration(
                                                    gradient: iconUrl.isNotEmpty
                                                        ? null
                                                        : LinearGradient(
                                                            begin: Alignment
                                                                .topLeft,
                                                            end: Alignment
                                                                .bottomRight,
                                                            colors: s.colors,
                                                          ),
                                                    color: iconUrl.isNotEmpty
                                                        ? context.themeSurface
                                                        : null,
                                                    border: selected
                                                        ? Border.all(
                                                            color: AppColors
                                                                .primary,
                                                            width: 2.w,
                                                          )
                                                        : (iconUrl.isNotEmpty
                                                              ? Border.all(
                                                                  color: context
                                                                      .themeOutline,
                                                                  width: 1.w,
                                                                )
                                                              : null),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          16.r,
                                                        ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color:
                                                            (iconUrl.isNotEmpty
                                                                    ? context
                                                                          .themeOutline
                                                                    : s.colors[0])
                                                                .withValues(
                                                                  alpha: 0.25,
                                                                ),
                                                        blurRadius: 8,
                                                        offset: const Offset(
                                                          0,
                                                          4,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  child: iconUrl.isNotEmpty
                                                      ? ClipRRect(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                15.r,
                                                              ),
                                                          child: Padding(
                                                            padding:
                                                                EdgeInsets.all(
                                                                  8.w,
                                                                ),
                                                            child: CachedNetworkImage(
                                                              imageUrl: iconUrl,
                                                              fit: BoxFit
                                                                  .contain,
                                                              fadeInDuration:
                                                                  Duration.zero,
                                                              fadeOutDuration:
                                                                  Duration.zero,
                                                              placeholder: (_, __) => Center(
                                                                child: SizedBox(
                                                                  width: 18.w,
                                                                  height: 18.w,
                                                                  child: CircularProgressIndicator(
                                                                    strokeWidth:
                                                                        2,
                                                                    color: AppColors
                                                                        .primary,
                                                                  ),
                                                                ),
                                                              ),
                                                              errorWidget:
                                                                  (
                                                                    _,
                                                                    __,
                                                                    ___,
                                                                  ) => Icon(
                                                                    s.icon,
                                                                    size: 24.sp,
                                                                    color: AppColors
                                                                        .primary,
                                                                  ),
                                                            ),
                                                          ),
                                                        )
                                                      : Icon(
                                                          s.icon,
                                                          size: 24.sp,
                                                          color: Colors.white,
                                                        ),
                                                ),
                                                SizedBox(height: 8.h),
                                                Text(
                                                  catName,
                                                  style: TextStyle(
                                                    fontSize: 11.sp,
                                                    fontWeight: FontWeight.w600,
                                                    color: selected
                                                        ? AppColors.primary
                                                        : context.themeFg,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }),
                                    ),
                                  );
                                },
                              ),
                            ),

                          // ── Recent searches ─────────────────────────
                          if (_recent.isNotEmpty)
                            FadeTransition(
                              opacity: _interval(0.1, 0.8),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  16.w,
                                  0,
                                  16.w,
                                  16.h,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          'RECENT',
                                          style: TextStyle(
                                            fontSize: 11.sp,
                                            fontWeight: FontWeight.w700,
                                            color: context.themeMutedFg,
                                            letterSpacing: 1.5,
                                          ),
                                        ),
                                        const Spacer(),
                                        GestureDetector(
                                          onTap: _clearRecent,
                                          child: Text(
                                            'Clear',
                                            style: TextStyle(
                                              fontSize: 11.sp,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                              letterSpacing: 0.4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    SizedBox(height: 12.h),
                                    Wrap(
                                      spacing: 8.w,
                                      runSpacing: 8.h,
                                      children: _recent.map((r) {
                                        // web: bg-secondary px-3.5 py-2 rounded-full + Clock icon
                                        return GestureDetector(
                                          onTap: () => _commitSearch(r),
                                          child: Container(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 14.w,
                                              vertical: 8.h,
                                            ),
                                            decoration: BoxDecoration(
                                              color: context.themeSurface,
                                              borderRadius:
                                                  BorderRadius.circular(999.r),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.history_rounded,
                                                  size: 14.sp,
                                                  color: context.themeMutedFg,
                                                ),
                                                SizedBox(width: 6.w),
                                                Text(
                                                  r,
                                                  style: TextStyle(
                                                    fontSize: 12.sp,
                                                    fontWeight: FontWeight.w500,
                                                    color: context.themeFg,
                                                  ),
                                                ),
                                                SizedBox(width: 6.w),
                                                GestureDetector(
                                                  behavior:
                                                      HitTestBehavior.opaque,
                                                  onTap: () => _removeRecent(r),
                                                  child: Padding(
                                                    padding: EdgeInsets.all(
                                                      2.w,
                                                    ),
                                                    child: Icon(
                                                      Icons.close_rounded,
                                                      size: 14.sp,
                                                      color:
                                                          context.themeMutedFg,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // ── Trending Now ────────────────────────────
                          if (!showResultsSection)
                            FadeTransition(
                              opacity: _interval(0.15, 0.85),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  16.w,
                                  0,
                                  16.w,
                                  16.h,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.auto_awesome,
                                          size: 16.sp,
                                          color: AppColors.primary,
                                        ),
                                        SizedBox(width: 8.w),
                                        Text(
                                          'TRENDING NOW',
                                          style: TextStyle(
                                            fontSize: 11.sp,
                                            fontWeight: FontWeight.w700,
                                            color: context.themeMutedFg,
                                            letterSpacing: 1.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                    SizedBox(height: 8.h),
                                    if (_loadingPopular)
                                      Padding(
                                        padding: EdgeInsets.only(top: 10.h),
                                        child: Center(
                                          child: SizedBox(
                                            width: 22.w,
                                            height: 22.w,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ),
                                      )
                                    else if (_popularError.isNotEmpty)
                                      Padding(
                                        padding: EdgeInsets.only(top: 10.h),
                                        child: Text(
                                          'Could not load: $_popularError',
                                          style: TextStyle(
                                            fontSize: 12.sp,
                                            color: context.themeMutedFg,
                                          ),
                                        ),
                                      )
                                    else
                                      ...List.generate(_trendingNow.length, (
                                        i,
                                      ) {
                                        final t = _trendingNow[i];
                                        return GestureDetector(
                                          onTap: () {
                                            _addRecent(t.title);
                                            Get.to(
                                              () => ListingDetailScreen(
                                                id: t.reelId,
                                              ),
                                            );
                                          },
                                          child: Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 10.h,
                                            ),
                                            child: Row(
                                              children: [
                                                // web: w-6 h-6 rounded-full bg-primary/10 number
                                                Container(
                                                  width: 24.w,
                                                  height: 24.w,
                                                  decoration: BoxDecoration(
                                                    color: AppColors.primary
                                                        .withValues(alpha: 0.1),
                                                    shape: BoxShape.circle,
                                                  ),
                                                  alignment: Alignment.center,
                                                  child: Text(
                                                    '${i + 1}',
                                                    style: TextStyle(
                                                      fontSize: 11.sp,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: AppColors.primary,
                                                    ),
                                                  ),
                                                ),
                                                SizedBox(width: 12.w),
                                                Expanded(
                                                  child: Text(
                                                    t.title,
                                                    style: TextStyle(
                                                      fontSize: 14.sp,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: context.themeFg,
                                                    ),
                                                  ),
                                                ),
                                                Icon(
                                                  Icons.trending_up_rounded,
                                                  size: 14.sp,
                                                  color: AppColors.primary,
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }),
                                  ],
                                ),
                              ),
                            ),

                          // ── Search results ───────────────────────────
                          if (showResultsSection)
                            Padding(
                              padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        'RESULTS',
                                        style: TextStyle(
                                          fontSize: 11.sp,
                                          fontWeight: FontWeight.w700,
                                          color: context.themeMutedFg,
                                          letterSpacing: 1.5,
                                        ),
                                      ),
                                      const Spacer(),
                                      if (_searching)
                                        SizedBox(
                                          width: 18.w,
                                          height: 18.w,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                    ],
                                  ),
                                  SizedBox(height: 12.h),
                                  if (!_searching && _visibleSearchResults.isEmpty)
                                    Text(
                                      'No results',
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        color: context.themeMutedFg,
                                      ),
                                    )
                                  else
                                    ..._visibleSearchResults.map((r) {
                                      final thumb = r.reelThumb ?? '';
                                      final priceLabel =
                                          formatReelPriceForDisplay(r.price);
                                      final showLoc = hasListingLocationText(
                                        r.location,
                                      );
                                      return Padding(
                                        padding: EdgeInsets.only(bottom: 12.h),
                                        child: GestureDetector(
                                          onTap: () {
                                            _addRecent(_queryController.text);
                                            Get.to(
                                              () => ListingDetailScreen(
                                                id: r.id,
                                                videoUrl: r.videoUrl,
                                                thumbnailUrl: thumb.isEmpty
                                                    ? null
                                                    : thumb,
                                                title: r.reelTitle,
                                                location: showLoc
                                                    ? r.location
                                                    : null,
                                                price: priceLabel.isEmpty
                                                    ? null
                                                    : priceLabel,
                                                sellerUserId: r.userId.isEmpty
                                                    ? null
                                                    : r.userId,
                                              ),
                                            );
                                          },
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: context.themeSurface,
                                              borderRadius:
                                                  BorderRadius.circular(16.r),
                                              border: Border.all(
                                                color: context.themeOutline,
                                                width: 1,
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: Row(
                                              children: [
                                                SizedBox(
                                                  width: 96.w,
                                                  height: 84.h,
                                                  child: _networkThumb(thumb),
                                                ),
                                                Expanded(
                                                  child: Padding(
                                                    padding: EdgeInsets.all(
                                                      10.w,
                                                    ),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          r.reelTitle,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 13.sp,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color:
                                                                context.themeFg,
                                                          ),
                                                        ),
                                                        if (showLoc) ...[
                                                          SizedBox(height: 2.h),
                                                          Text(
                                                            r.location,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 11.sp,
                                                              color: context
                                                                  .themeMutedFg,
                                                            ),
                                                          ),
                                                        ],
                                                        if (priceLabel
                                                            .isNotEmpty) ...[
                                                          SizedBox(
                                                            height: showLoc
                                                                ? 4.h
                                                                : 2.h,
                                                          ),
                                                          Text(
                                                            priceLabel,
                                                            style: TextStyle(
                                                              fontSize: 12.sp,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: AppColors
                                                                  .primary,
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
                                      );
                                    }),
                                  if (_loadingMoreSearch)
                                    Padding(
                                      padding: EdgeInsets.only(top: 12.h),
                                      child: Center(
                                        child: SizedBox(
                                          width: 22.w,
                                          height: 22.w,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),

                          // ── Popular Near You (2-col grid with real images) ──
                          if (!showResultsSection)
                            FadeTransition(
                              opacity: _interval(0.25, 1.0),
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 16.w),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'POPULAR NEAR YOU',
                                      style: TextStyle(
                                        fontSize: 11.sp,
                                        fontWeight: FontWeight.w700,
                                        color: context.themeMutedFg,
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                    SizedBox(height: 12.h),
                                    GridView.builder(
                                      shrinkWrap: true,
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: 2,
                                            childAspectRatio: 4 / 5,
                                            crossAxisSpacing: 12.w,
                                            mainAxisSpacing: 12.h,
                                          ),
                                      itemCount: _popularNearMe.length,
                                      itemBuilder: (_, i) {
                                        final item = _popularNearMe[i];
                                        return GestureDetector(
                                          onTap: () {
                                            _addRecent(item.title);
                                            Get.to(
                                              () => ListingDetailScreen(
                                                id: item.reelId,
                                                videoUrl: item.videoUrl,
                                                thumbnailUrl:
                                                    item.imageUrl.isEmpty
                                                    ? null
                                                    : item.imageUrl,
                                              ),
                                            );
                                          },
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: context.themeSurface,
                                              borderRadius:
                                                  BorderRadius.circular(16.r),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: context.themeFg
                                                      .withValues(alpha: 0.08),
                                                  blurRadius: 8,
                                                  offset: const Offset(0, 4),
                                                ),
                                              ],
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Stack(
                                                    fit: StackFit.expand,
                                                    children: [
                                                      _networkThumb(
                                                        item.imageUrl,
                                                      ),
                                                      // Bottom scrim: same primary-tinted gradient family as thumb base
                                                      Positioned(
                                                        left: 0,
                                                        right: 0,
                                                        bottom: 0,
                                                        height: 56.h,
                                                        child: IgnorePointer(
                                                          child: DecoratedBox(
                                                            decoration: BoxDecoration(
                                                              gradient: LinearGradient(
                                                                begin: Alignment
                                                                    .bottomCenter,
                                                                end: Alignment
                                                                    .topCenter,
                                                                colors: [
                                                                  AppColors
                                                                      .primary
                                                                      .withValues(
                                                                        alpha:
                                                                            0.72,
                                                                      ),
                                                                  AppColors
                                                                      .primary
                                                                      .withValues(
                                                                        alpha:
                                                                            0.0,
                                                                      ),
                                                                ],
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Padding(
                                                  padding: EdgeInsets.all(10.w),
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        item.title,
                                                        style: TextStyle(
                                                          fontSize: 12.sp,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color:
                                                              context.themeFg,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      SizedBox(height: 2.h),
                                                      Text(
                                                        'Reel #${item.reelId}',
                                                        style: TextStyle(
                                                          fontSize: 10.sp,
                                                          color: context
                                                              .themeMutedFg,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    if (_loadingMorePopular)
                                      Padding(
                                        padding: EdgeInsets.only(top: 12.h),
                                        child: Center(
                                          child: SizedBox(
                                            width: 22.w,
                                            height: 22.w,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  if (!widget.embedInDashboard)
                    HomeBottomNav(
                      currentIndex: 1,
                      onTabSelected: (i) =>
                          Get.offAll(() => DashboardScreen(initialIndex: i)),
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

/// Bottom sheet: state/city from `/user/get-states` + `/user/get-cities`; avoids StatefulBuilder issues.
class _SearchFiltersSheet extends StatefulWidget {
  const _SearchFiltersSheet({
    required this.userId,
    required this.initialStateName,
    required this.initialCityName,
    required this.initialAreaName,
    required this.initialCategoryId,
    required this.categories,
    required this.onApply,
  });

  final String userId;
  final String initialStateName;
  final String initialCityName;
  final String initialAreaName;
  final String initialCategoryId;
  final List<CategoryModel> categories;
  final void Function(
    String stateName,
    String cityName,
    String areaName,
    String categoryId,
  )
  onApply;

  @override
  State<_SearchFiltersSheet> createState() => _SearchFiltersSheetState();
}

class _SearchFiltersSheetState extends State<_SearchFiltersSheet> {
  List<StateModel> _states = const [];
  bool _loadingStates = true;
  String? _stateId;
  late String _categoryId;
  late final TextEditingController _areaController;
  late final FocusNode _areaFocusNode;
  AreaGeoBias? _areaBias;
  bool _areaGeoLoading = false;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.initialCategoryId;
    _areaController = TextEditingController(
      text: widget.initialAreaName.trim(),
    );
    _areaFocusNode = FocusNode();
    _loadStatesAndRestore();
  }

  @override
  void dispose() {
    _areaController.dispose();
    _areaFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadStatesAndRestore() async {
    final list = await ApiService.getStates(widget.userId);
    if (!mounted) return;
    setState(() {
      _states = list;
      _loadingStates = false;
    });
    final sn = widget.initialStateName.trim();
    if (sn.isEmpty) return;
    StateModel? found;
    for (final s in list) {
      if (s.stateName.toLowerCase() == sn.toLowerCase()) {
        found = s;
        break;
      }
    }
    if (found == null || !mounted) return;
    setState(() => _stateId = found!.id);
    await _refreshAreaGeoBias();
  }

  Future<void> _onStateChanged(String? id) async {
    setState(() {
      _stateId = id;
      _areaBias = null;
    });
    if (id == null || id.isEmpty) return;
    await _refreshAreaGeoBias();
  }

  String _selectedStateName() {
    final sid = _stateId;
    if (sid == null || sid.isEmpty) return '';
    for (final s in _states) {
      if (s.id == sid) return s.stateName.trim();
    }
    return '';
  }

  Future<void> _refreshAreaGeoBias() async {
    final stateName = _selectedStateName();
    if (stateName.isEmpty) {
      if (mounted) {
        setState(() {
          _areaBias = null;
          _areaGeoLoading = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _areaGeoLoading = true);
    final bias = await geocodeAreaSearchBias(
      city: '',
      state: stateName,
    );
    if (!mounted) return;
    setState(() {
      _areaBias = bias;
      _areaGeoLoading = false;
    });
  }

  void _clearAll() {
    setState(() {
      _stateId = null;
      _areaController.text = '';
      _areaBias = null;
      _areaGeoLoading = false;
      _categoryId = '';
    });
  }

  void _apply() {
    var stateName = '';
    final sid = _stateId;
    if (sid != null && sid.isNotEmpty) {
      for (final s in _states) {
        if (s.id == sid) {
          stateName = s.stateName;
          break;
        }
      }
    }
    var cityName = '';
    final cat = _categoryId;
    final areaName = _areaController.text.trim();
    Navigator.of(context).pop();
    final callback = widget.onApply;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      callback(stateName, cityName, areaName, cat);
    });
  }

  String? _categoryDropdownValue() {
    final id = _categoryId;
    if (!widget.categories.any((c) => c.id == id)) return null;
    return id;
  }

  bool get _anyActive =>
      (_stateId != null && _stateId!.isNotEmpty) ||
      _areaController.text.trim().isNotEmpty ||
      _categoryId.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final cats = widget.categories;

    return Container(
      padding: EdgeInsets.only(
        left: 16.w,
        right: 16.w,
        top: 12.h,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16.h,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Filters',
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: context.themeFg,
                    ),
                  ),
                  const Spacer(),
                  if (_anyActive)
                    GestureDetector(
                      onTap: _clearAll,
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  SizedBox(width: 14.w),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Icon(
                      Icons.close_rounded,
                      size: 20.sp,
                      color: context.themeMutedFg,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14.h),

              Text(
                'State',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: context.themeMutedFg,
                ),
              ),
              SizedBox(height: 8.h),
              if (_loadingStates)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 12.h),
                  child: Center(
                    child: SizedBox(
                      width: 22.w,
                      height: 22.w,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                )
              else
                DropdownButtonFormField<String?>(
                  value:
                      _stateId != null &&
                          _stateId!.isNotEmpty &&
                          _states.any((s) => s.id == _stateId)
                      ? _stateId
                      : null,
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'All states',
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: context.themeFg,
                        ),
                      ),
                    ),
                    ..._states.map(
                      (s) => DropdownMenuItem<String?>(
                        value: s.id,
                        child: Text(
                          s.stateName,
                          style: TextStyle(
                            fontSize: 14.sp,
                            color: context.themeFg,
                          ),
                        ),
                      ),
                    ),
                  ],
                  onChanged: (v) => _onStateChanged(v),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: context.themeSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14.r),
                      borderSide: BorderSide(color: context.themeOutline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14.r),
                      borderSide: BorderSide(color: context.themeOutline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14.r),
                      borderSide: const BorderSide(color: AppColors.primary),
                    ),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12.w,
                      vertical: 10.h,
                    ),
                  ),
                ),
              SizedBox(height: 12.h),

              Text(
                'Area',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: context.themeMutedFg,
                ),
              ),
              SizedBox(height: 8.h),
              Builder(
                builder: (context) {
                  final stateName = _selectedStateName();

                  InputDecoration deco({required String hint}) {
                    return InputDecoration(
                      hintText: hint,
                      filled: true,
                      fillColor: context.themeSurface,
                      // border: OutlineInputBorder(
                      //   borderRadius: BorderRadius.circular(14.r),
                      //   borderSide: BorderSide(color: context.themeOutline),
                      // ),
                      // enabledBorder: OutlineInputBorder(
                      //   borderRadius: BorderRadius.circular(14.r),
                      //   borderSide: BorderSide(color: context.themeOutline),
                      // ),
                      // focusedBorder: OutlineInputBorder(
                      //   borderRadius: BorderRadius.circular(14.r),
                      //   borderSide: const BorderSide(color: AppColors.primary),
                      // ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 10.h,
                      ),
                      suffixIcon: IconButton(
                        tooltip: 'Clear',
                        onPressed: () {
                          _areaController.clear();
                          FocusScope.of(context).unfocus();
                          setState(() {});
                        },
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18.sp,
                          color: context.themeMutedFg,
                        ),
                      ),
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_stateId == null ||
                          _stateId!.isEmpty) ...[
                        TextFormField(
                          controller: _areaController,
                          focusNode: _areaFocusNode,
                          readOnly: true,
                          decoration: deco(hint: 'Select State first'),
                        ),
                      ] else
                        AreaPlacesAutocompleteField(
                          controller: _areaController,
                          focusNode: _areaFocusNode,
                          decoration: deco(hint: 'Search area'),
                          city: '',
                          state: stateName,
                          bias: _areaBias,
                          minChars: 2,
                          onRejected: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Please choose area from selected state',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                          onSelected: (_) => setState(() {}),
                        ),
                      if (_areaGeoLoading) ...[
                        SizedBox(height: 6.h),
                        SizedBox(
                          width: 16.w,
                          height: 16.w,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
              SizedBox(height: 12.h),

              Text(
                'Category',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: context.themeMutedFg,
                ),
              ),
              SizedBox(height: 8.h),
              DropdownButtonFormField<String>(
                value: _categoryDropdownValue(),
                items: cats
                    .map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(c.categoryName),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (v) =>
                    setState(() => _categoryId = (v ?? '').toString()),
                decoration: InputDecoration(
                  hintText: 'Select category',
                  filled: true,
                  fillColor: context.themeSurface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: BorderSide(color: context.themeOutline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: BorderSide(color: context.themeOutline),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: const BorderSide(color: AppColors.primary),
                  ),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 10.h,
                  ),
                ),
              ),

              SizedBox(height: 16.h),
              SizedBox(
                width: double.infinity,
                height: 46.h,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                  ),
                  onPressed: _apply,
                  child: Text(
                    'Apply',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
