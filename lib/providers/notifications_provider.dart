import 'package:flutter/foundation.dart';

import '../models/notification_model.dart';
import '../services/api_service.dart';

/// Notifications list. Load via ApiService.
class NotificationsProvider extends ChangeNotifier {
  List<NotificationModel> _list = [];
  bool _loading = false;
  String? _lastUserId;
  /// True after a completed fetch for [_lastUserId] (including empty list).
  bool _fetchCompleted = false;
  int _unreadCount = 0;

  List<NotificationModel> get notifications => List.unmodifiable(_list);
  bool get loading => _loading;
  int get unreadCount => _unreadCount;

  Future<void> load(String userId) async {
    if (userId.isEmpty) return;
    if (_loading) return;
    if (_lastUserId == userId && _fetchCompleted) return;
    _lastUserId = userId;
    _fetchCompleted = false;
    _loading = true;
    notifyListeners();
    try {
      _list = await ApiService.getNotifications(userId);
      _unreadCount = _list.where((n) => !n.isRead).length;
    } catch (_) {
      _list = [];
      _unreadCount = 0;
    } finally {
      _loading = false;
      _fetchCompleted = true;
      notifyListeners();
    }
  }

  Future<void> refreshUnreadCount() async {
    try {
      final c = await ApiService.getUnreadNotificationCount();
      _unreadCount = c < 0 ? 0 : c;
      notifyListeners();
    } catch (_) {
      // ignore
    }
  }

  Future<bool> markReadSingle(String notificationId) async {
    final id = int.tryParse(notificationId.trim()) ?? 0;
    if (id <= 0) return false;
    try {
      final res = await ApiService.markNotificationRead(notificationId: id);
      if (!res.success) return false;
      _list = _list
          .map((n) => n.id == notificationId ? _copyRead(n) : n)
          .toList(growable: false);
      _unreadCount = _list.where((n) => !n.isRead).length;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> markReadAll() async {
    try {
      final res = await ApiService.markNotificationRead(markAll: true);
      if (!res.success) return false;
      _list = _list.map(_copyRead).toList(growable: false);
      _unreadCount = 0;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  NotificationModel _copyRead(NotificationModel n) {
    if (n.isRead) return n;
    return NotificationModel(
      id: n.id,
      isRead: true,
      message: n.message,
      createdDate: n.createdDate,
      userId: n.userId,
      senderId: n.senderId,
      type: n.type,
      title: n.title,
      reelId: n.reelId,
      conversationId: n.conversationId,
      fullName: n.fullName,
      profilePhoto: n.profilePhoto,
      reelTitle: n.reelTitle,
      reelThumb: n.reelThumb,
    );
  }

  void clear() {
    _list = [];
    _lastUserId = null;
    _fetchCompleted = false;
    _unreadCount = 0;
    notifyListeners();
  }
}
