import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One blocked account, kept with its display name so the management screen
/// can show something friendlier than a numeric id.
class BlockedUser {
  const BlockedUser({required this.id, required this.name});

  final String id;
  final String name;

  String get displayName => name.trim().isEmpty ? 'Account $id' : name.trim();

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  static BlockedUser? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    return BlockedUser(id: id, name: (raw['name'] ?? '').toString());
  }
}

/// Device-local block list, keyed by the reel owner's `user_id`.
///
/// App Store Review Guideline 1.2 requires any app hosting user-generated
/// content to give users a way to block abusive users. Blocks are persisted in
/// [SharedPreferences] and applied wherever a feed is built, so they take
/// effect immediately and survive a restart without depending on a backend
/// endpoint that does not exist yet.
///
/// TODO(backend): mirror each block to `POST /user/block-user` once the API
/// exposes it, so a block follows the account across devices and the server can
/// stop sending that user's reels in the first place.
class BlockedUsersService extends ChangeNotifier {
  BlockedUsersService._();

  static final BlockedUsersService instance = BlockedUsersService._();

  static const String _prefsKey = 'blocked_users_v1';

  final List<BlockedUser> _list = <BlockedUser>[];
  final Set<String> _ids = <String>{};
  bool _loaded = false;

  /// Blocked accounts, most recently blocked first.
  List<BlockedUser> get blocked => List.unmodifiable(_list);

  bool get isLoaded => _loaded;

  int get count => _list.length;

  bool isBlocked(String? userId) {
    final id = (userId ?? '').trim();
    if (id.isEmpty) return false;
    return _ids.contains(id);
  }

  /// Reads the stored list. Safe to call more than once; only the first call
  /// touches disk. Call during app start-up, before the first feed is built.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final e in decoded) {
            final u = BlockedUser.fromJson(e);
            if (u != null && _ids.add(u.id)) _list.add(u);
          }
        }
      }
    } catch (_) {
      // A corrupt or unreadable store must not stop the app from opening.
      _list.clear();
      _ids.clear();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<bool> block(String? userId, {String name = ''}) async {
    final id = (userId ?? '').trim();
    if (id.isEmpty) return false;
    if (!_ids.add(id)) return true; // already blocked
    _list.insert(0, BlockedUser(id: id, name: name));
    notifyListeners();
    return _persist();
  }

  Future<bool> unblock(String? userId) async {
    final id = (userId ?? '').trim();
    if (id.isEmpty) return false;
    if (!_ids.remove(id)) return true; // was not blocked
    _list.removeWhere((u) => u.id == id);
    notifyListeners();
    return _persist();
  }

  Future<bool> unblockAll() async {
    if (_list.isEmpty) return true;
    _list.clear();
    _ids.clear();
    notifyListeners();
    return _persist();
  }

  Future<bool> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.setString(
        _prefsKey,
        jsonEncode(_list.map((u) => u.toJson()).toList()),
      );
    } catch (_) {
      return false;
    }
  }
}
