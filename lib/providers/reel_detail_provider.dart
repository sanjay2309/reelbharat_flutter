import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../models/reel_model.dart';
import '../services/api_service.dart';

/// Single reel detail from get-reel-detail API — listing detail screen.
class ReelDetailProvider extends ChangeNotifier {
  ReelModel? _detail;
  bool _loading = false;
  String? _error;
  String? _lastFetchKey;
  /// True after a finished fetch for [_lastFetchKey] (success or error).
  bool _fetchCompleted = false;
  int _fetchSeq = 0;

  ReelModel? get detail => _detail;
  bool get loading => _loading;
  String? get error => _error;

  /// [listingOwnerUserId] = API `user_id` (seller / receiver) when opening someone else's listing.
  Future<void> load(
    String reelId, {
    String? listingOwnerUserId,
  }) async {
    if (reelId.isEmpty) return;
    final key = '${reelId.trim()}|${listingOwnerUserId ?? ''}';
    if (_loading && _lastFetchKey == key) return;
    if (_lastFetchKey == key && _fetchCompleted) return;
    _lastFetchKey = key;
    _fetchCompleted = false;
    final seq = ++_fetchSeq;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final d = await ApiService.getReelDetail(
        reelId,
        userId: listingOwnerUserId,
      );
      if (seq != _fetchSeq) return;
      _detail = d;
      if (_detail == null) _error = 'Failed to load details';
      _logReelScript(d);
    } catch (_) {
      if (seq != _fetchSeq) return;
      _detail = null;
      _error = 'Failed to load details';
    } finally {
      if (seq == _fetchSeq) {
        _loading = false;
        _fetchCompleted = true;
        notifyListeners();
      }
    }
  }

  void clear() {
    _detail = null;
    _error = null;
    _lastFetchKey = null;
    _fetchCompleted = false;
    notifyListeners();
  }
}

void _logReelScript(ReelModel? d) {
  final raw = d?.script?.trim();
  if (raw == null || raw.isEmpty) {
    developer.log('reel script: (none)', name: 'ReelDetail');
    return;
  }
  try {
    final decoded = jsonDecode(raw);
    final pretty = const JsonEncoder.withIndent('  ').convert(decoded);
    developer.log('reel script (parsed JSON):\n$pretty', name: 'ReelDetail');
  } catch (_) {
    developer.log('reel script (raw, not JSON):\n$raw', name: 'ReelDetail');
  }
}
