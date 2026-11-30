import 'package:flutter/foundation.dart';

import '../models/reel_model.dart';
import '../services/api_service.dart';

/// My listings. Load via ApiService.
class MyListingsProvider extends ChangeNotifier {
  List<ReelModel> _list = [];
  bool _loading = false;
  String? _lastUserId;
  bool _fetchCompleted = false;

  List<ReelModel> get listings => List.unmodifiable(_list);
  bool get loading => _loading;

  Future<void> load(String userId) async {
    if (userId.isEmpty) return;
    if (_loading) return;
    if (_lastUserId == userId && _fetchCompleted) return;
    _lastUserId = userId;
    _fetchCompleted = false;
    _loading = true;
    notifyListeners();
    try {
      _list = await ApiService.getMyListings(userId);
    } catch (_) {
      _list = [];
    } finally {
      _loading = false;
      _fetchCompleted = true;
      notifyListeners();
    }
  }

  /// Always refetch (e.g. after edit/repost). Unlike [load], ignores the
  /// one-shot cache so the list updates when returning to this screen.
  Future<void> refresh(String userId) async {
    if (userId.isEmpty) return;
    _lastUserId = userId;
    _loading = true;
    notifyListeners();
    try {
      _list = await ApiService.getMyListings(userId);
    } catch (_) {
      _list = [];
    } finally {
      _loading = false;
      _fetchCompleted = true;
      notifyListeners();
    }
  }

  void clear() {
    _list = [];
    _lastUserId = null;
    _fetchCompleted = false;
    notifyListeners();
  }

  void removeByReelId(String reelId) {
    final next = _list.where((r) => r.id != reelId).toList(growable: false);
    if (next.length == _list.length) return;
    _list = next;
    notifyListeners();
  }
}
