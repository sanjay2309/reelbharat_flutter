import 'package:flutter/foundation.dart';

import '../models/category_model.dart';
import '../core/api/api_constants.dart';
import '../models/reel_model.dart';
import '../services/api_service.dart';
import '../services/blocked_users_service.dart';
import '../utils/date_format_utils.dart';
import '../utils/listing_display.dart';

/// Reel item — API + UI mate (videoUrl from get-reels)
typedef ReelItem = ({
  int id,
  String userId,
  String title,
  String location,
  String price,
  String seller,
  int likes,
  int comments,
  int shares,
  int saves,
  String category,
  String time,
  String videoUrl,
  String thumbUrl,
  bool isBoosted,
  /// From get-reels when present; used to open Create Reel With Us on recreate.
  String? creationMethod,
  /// Category template language (`language_id` from get-reels).
  int? languageId,
  /// Alignment JSON for word subtitles; only when API sends non-empty `script`.
  String? script,
});

/// Reels + category + like/save state. Load from get-reels API.
class ReelsProvider extends ChangeNotifier {
  List<ReelItem> _reels = [];
  String _activeCategory = '';
  String? _lastLoadedCategoryId;
  /// Same as [categoryId] passed to the in-flight [getReels] request (including `''` for All).
  String? _inFlightCategoryId;
  int _fetchSeq = 0;
  bool _loading = false;
  bool _loadingMore = false;
  int _page = 1;
  static const int _limit = 5;
  bool _hasMore = true;
  /// True after any `loadReels` run finishes (success/error). False until first fetch completes.
  bool _reelsFetchCompleted = false;
  final Set<int> _liked = {};
  final Set<int> _saved = {};
  String? _priorityReelId;

  List<ReelItem> get reels => List.unmodifiable(_reels);
  String get activeCategory => _activeCategory;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  bool get hasMore => _hasMore;
  bool get reelsFetchCompleted => _reelsFetchCompleted;
  Set<int> get liked => Set.unmodifiable(_liked);
  Set<int> get saved => Set.unmodifiable(_saved);
  String? get priorityReelId => _priorityReelId;

  void setPriorityReelId(String? val) {
    _priorityReelId = val;
    notifyListeners();
  }

  void clearPriorityReelId() {
    _priorityReelId = null;
    notifyListeners();
  }

  /// Reels for current category (no "All" — always one category selected)
  /// Feed as shown to the user: reels whose owner the user has blocked are
  /// removed here (App Store Review Guideline 1.2). Filtering at the getter
  /// means a block applies to already-loaded pages too, not just the next fetch.
  List<ReelItem> get filteredReels => List.unmodifiable(
    _reels.where((r) => !BlockedUsersService.instance.isBlocked(r.userId)),
  );

  /// Rebuild consumers after the block list changes.
  void refreshFilters() => notifyListeners();

  void setCategory(String category) {
    if (_activeCategory == category) return;
    _activeCategory = category;
    notifyListeners();
  }

  void toggleLike(int id) {
    final wasLiked = _liked.contains(id);
    if (wasLiked) {
      _liked.remove(id);
    } else {
      _liked.add(id);
    }
    // Update reel's likes count so home screen shows correct number
    final i = _reels.indexWhere((r) => r.id == id);
    if (i >= 0) {
      final r = _reels[i];
      final newLikes = wasLiked ? (r.likes - 1).clamp(0, 0x7fffffff) : r.likes + 1;
      _reels = [
        ..._reels.sublist(0, i),
        (id: r.id, userId: r.userId, title: r.title, location: r.location, price: r.price, seller: r.seller, likes: newLikes, comments: r.comments, shares: r.shares, saves: r.saves, category: r.category, time: r.time, videoUrl: r.videoUrl, thumbUrl: r.thumbUrl, isBoosted: r.isBoosted, creationMethod: r.creationMethod, languageId: r.languageId, script: r.script),
        ..._reels.sublist(i + 1),
      ];
    }
    notifyListeners();
  }

  void toggleSave(int id) {
    final wasSaved = _saved.contains(id);
    setSaveStatus(id, !wasSaved);
  }

  void setSaveStatus(int id, bool isSaved) {
    final wasSaved = _saved.contains(id);
    if (wasSaved == isSaved) return;
    if (isSaved) {
      _saved.add(id);
    } else {
      _saved.remove(id);
    }
    // Update reel's saves count so home screen shows correct number
    final i = _reels.indexWhere((r) => r.id == id);
    if (i >= 0) {
      final r = _reels[i];
      final newSaves = isSaved ? r.saves + 1 : (r.saves - 1).clamp(0, 0x7fffffff);
      _reels = [
        ..._reels.sublist(0, i),
        (id: r.id, userId: r.userId, title: r.title, location: r.location, price: r.price, seller: r.seller, likes: r.likes, comments: r.comments, shares: r.shares, saves: newSaves, category: r.category, time: r.time, videoUrl: r.videoUrl, thumbUrl: r.thumbUrl, isBoosted: r.isBoosted, creationMethod: r.creationMethod, languageId: r.languageId, script: r.script),
        ..._reels.sublist(i + 1),
      ];
    }
    notifyListeners();
  }

  void incrementShare(int id) {
    final i = _reels.indexWhere((r) => r.id == id);
    if (i >= 0) {
      final r = _reels[i];
      _reels = [
        ..._reels.sublist(0, i),
        (id: r.id, userId: r.userId, title: r.title, location: r.location, price: r.price, seller: r.seller, likes: r.likes, comments: r.comments, shares: r.shares + 1, saves: r.saves, category: r.category, time: r.time, videoUrl: r.videoUrl, thumbUrl: r.thumbUrl, isBoosted: r.isBoosted, creationMethod: r.creationMethod, languageId: r.languageId, script: r.script),
        ..._reels.sublist(i + 1),
      ];
      notifyListeners();
    }
  }

  /// Like/unlike reel. Calls like-count API with is_like 1 (like) or 0 (unlike), then updates state from API.
  Future<void> submitLike(String userId, int reelId) async {
    final willBeLiked = !_liked.contains(reelId);
    if (userId.isNotEmpty) {
      await ApiService.likeCount(userId, reelId, isLike: willBeLiked);
    }
    toggleLike(reelId);
  }

  /// Save/unsave reel. Calls save-list API with is_save 1 (save) or 0 (unsave), then updates state.
  Future<void> submitSave(String userId, int reelId) async {
    final wasSaved = _saved.contains(reelId);
    final isSave = !wasSaved;
    setSaveStatus(reelId, isSave);
    if (userId.isNotEmpty) {
      try {
        final res = await ApiService.saveList(userId, reelId, isSave: isSave);
        if (!res.success) setSaveStatus(reelId, wasSaved);
      } catch (_) {
        setSaveStatus(reelId, wasSaved);
      }
    }
  }

  /// Share reel: call share-count API then update state.
  Future<void> submitShare(String userId, int reelId) async {
    await ApiService.shareCount(reelId);
    incrementShare(reelId);
  }

  void setReels(List<ReelItem> list) {
    _reels = list;
    notifyListeners();
  }

  /// Load reels from get-reels API. categoryId: "" = All, else category id.
  Future<void> loadReels(String categoryId, List<CategoryModel> categories, {String? userId, String? priorityReelId}) async {
    if (categoryId == _lastLoadedCategoryId) return;
    // Avoid stacking duplicate get-reels for the same category while a request is still open.
    if (_loading && _inFlightCategoryId == categoryId) return;

    final seq = ++_fetchSeq;
    _inFlightCategoryId = categoryId;
    _loading = true;
    _loadingMore = false;
    _page = 1;
    _hasMore = true;
    notifyListeners();
    try {
      final pId = priorityReelId ?? _priorityReelId;
      final res = await ApiService.getReels(
        categoryId,
        userId: userId,
        page: _page,
        limit: _limit,
        priorityReelId: pId,
      );
      if (pId != null) {
        _priorityReelId = null;
      }
      final list = res.reels;
      if (seq != _fetchSeq) return;
      _liked.clear();
      _saved.clear();
      for (final r in list) {
        final id = int.tryParse(r.id) ?? 0;
        if (r.isLike == 1) _liked.add(id);
        if (r.isSave == 1) _saved.add(id);
      }
      _reels = list.map((r) => _reelModelToItem(r, categories)).toList();
      _hasMore = res.pagination?.hasMore ?? (list.length >= _limit);
      _lastLoadedCategoryId = categoryId;
    } catch (_) {
      if (seq != _fetchSeq) return;
      _reels = [];
      _hasMore = false;
    } finally {
      if (seq == _fetchSeq) {
        _loading = false;
        _inFlightCategoryId = null;
        _reelsFetchCompleted = true;
        notifyListeners();
      }
    }
  }

  /// Load next page for current category (append).
  Future<void> loadMore(List<CategoryModel> categories, {String? userId}) async {
    if (_loadingMore || _loading) return;
    if (!_hasMore) return;
    final categoryId = _lastLoadedCategoryId ?? _activeCategory;
    final seq = ++_fetchSeq;
    _loadingMore = true;
    notifyListeners();
    try {
      final nextPage = _page + 1;
      final res = await ApiService.getReels(
        categoryId,
        userId: userId,
        page: nextPage,
        limit: _limit,
      );
      if (seq != _fetchSeq) return;
      _page = nextPage;
      final incoming = res.reels;
      for (final r in incoming) {
        final id = int.tryParse(r.id) ?? 0;
        if (r.isLike == 1) _liked.add(id);
        if (r.isSave == 1) _saved.add(id);
      }
      final items = incoming.map((r) => _reelModelToItem(r, categories)).toList();
      _reels = [..._reels, ...items];
      _hasMore = res.pagination?.hasMore ?? (incoming.length >= _limit);
    } catch (_) {
      if (seq != _fetchSeq) return;
      _hasMore = false;
    } finally {
      if (seq == _fetchSeq) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  static String _categoryName(String categoryId, List<CategoryModel> categories) {
    for (final c in categories) {
      if (c.id == categoryId) return c.categoryName;
    }
    return 'Other';
  }

  static String _formatPrice(String raw) => formatReelPriceForDisplay(raw);

  static ReelItem _reelModelToItem(ReelModel r, List<CategoryModel> categories) {
    final id = int.tryParse(r.id) ?? 0;
    final timeAgo = formatTimeAgo(r.createdDate);
    final sellerName = (r.seller ?? '').trim().isNotEmpty
        ? r.seller!.trim()
        : ((r.fullName ?? '').trim().isNotEmpty ? r.fullName!.trim() : 'Seller');
    return (
      id: id,
      userId: r.userId,
      title: r.reelTitle,
      location: r.location,
      price: _formatPrice(r.price),
      seller: sellerName,
      likes: r.totalLike ?? 0,
      comments: r.totalComment ?? 0,
      shares: r.totalShare ?? 0,
      saves: r.saveCount ?? 0,
      category: _categoryName(r.categoryId, categories),
      time: timeAgo.isEmpty ? 'just now' : timeAgo,
      videoUrl: r.videoUrl,
      // Full image URL: API `reel_thumb` (or aliases on ReelModel) + uploads base when relative.
      thumbUrl: ApiConstants.profilePhotoUrl(r.reelThumb),
      isBoosted: r.isBoosted,
      creationMethod: r.creationMethod,
      languageId: r.languageId,
      script: r.script,
    );
  }

  void clearReels() {
    _reels = [];
    _lastLoadedCategoryId = null;
    _inFlightCategoryId = null;
    _page = 1;
    _hasMore = true;
    _loadingMore = false;
    _reelsFetchCompleted = false;
    notifyListeners();
  }

  /// Clear cache so next loadReels fetches fresh data (e.g. pull-to-refresh).
  /// Invalidates any in-flight request so refresh is not blocked by dedupe.
  void clearLastLoadedCategoryId() {
    _lastLoadedCategoryId = null;
    _inFlightCategoryId = null;
    _fetchSeq++;
    if (_loading) {
      _loading = false;
      notifyListeners();
    }
  }
}
