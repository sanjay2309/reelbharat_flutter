import 'package:flutter/foundation.dart';

import '../models/saved_listing_model.dart';
import '../services/api_service.dart';

/// Saved listings. Load via ApiService.
class SavedListingsProvider extends ChangeNotifier {
  List<SavedListingModel> _list = [];
  bool _loading = false;
  String? _lastUserId;
  bool _fetchCompleted = false;

  List<SavedListingModel> get listings => List.unmodifiable(_list);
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
      _list = await ApiService.getSavedListings(userId);
    } catch (_) {
      _list = [];
    } finally {
      _loading = false;
      _fetchCompleted = true;
      notifyListeners();
    }
  }

  /// Always refetch latest saved listings (ignore one-shot cache).
  Future<void> refresh(String userId) async {
    if (userId.isEmpty) return;
    _lastUserId = userId;
    _loading = true;
    notifyListeners();
    try {
      _list = await ApiService.getSavedListings(userId);
    } catch (_) {
      _list = [];
    } finally {
      _loading = false;
      _fetchCompleted = true;
      notifyListeners();
    }
  }

  void removeLocally(String id) {
    _list = _list.where((e) => e.id != id).toList();
    notifyListeners();
  }

  void removeReelLocally(String reelId) {
    _list = _list.where((e) => e.reelId != reelId).toList();
    notifyListeners();
  }

  void clear() {
    _list = [];
    _lastUserId = null;
    _fetchCompleted = false;
    notifyListeners();
  }
}
