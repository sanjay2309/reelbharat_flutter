import 'dart:math';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Firebase Cloud Messaging + local notifications (foreground + background).
class PushNotificationsService {
  static const String channelId = 'reelbharat_default';
  static const String channelName = 'ReelBharat';

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  static bool _initialized = false;

  static Future<void> ensureInitialized() async {
    if (_initialized) return;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: iosInit,
    );
    // Foreground notifications rely on local-notification plugin.
    await _local.initialize(settings: initSettings);

    // iOS local notification permission (separate from FCM permission).
    try {
      final ios = _local.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();
      await ios?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {}

    const channel = AndroidNotificationChannel(
      channelId,
      channelName,
      description: 'ReelBharat notifications',
      importance: Importance.high,
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);

    _initialized = true;
  }

  static Future<void> initFirebaseMessaging() async {
    await ensureInitialized();

    final fm = FirebaseMessaging.instance;

    // Android 13+ will prompt; iOS will prompt too (safe to call on Android).
    await fm.requestPermission(alert: true, badge: true, sound: true);

    // Android 13+ runtime permission for *local* notifications (needed for foreground notifications).
    try {
      final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
      await android?.requestNotificationsPermission();
    } catch (_) {
      // Best-effort only (older plugin versions / platforms).
    }

    // iOS foreground presentation (no-op on Android).
    await fm.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    FirebaseMessaging.onMessage.listen((m) {
      if (kDebugMode) {
        debugPrint(
          '[push] onMessage data=${m.data} title=${m.notification?.title}',
        );
      }
      showRemoteMessage(m);
    });

    // When user taps a notification and app opens/resumes.
    FirebaseMessaging.onMessageOpenedApp.listen((m) {
      if (kDebugMode) {
        debugPrint('[push] onMessageOpenedApp data=${m.data}');
      }
    });

    final initial = await fm.getInitialMessage();
    if (initial != null && kDebugMode) {
      debugPrint('[push] getInitialMessage data=${initial.data}');
    }
  }

  static Future<void> showRemoteMessage(RemoteMessage message) async {
    await ensureInitialized();

    final title =
        (message.notification?.title ?? message.data['title'] ?? 'ReelBharat')
            .toString();
    // Backend commonly uses `message` for body.
    final body = (message.notification?.body ??
            message.data['body'] ??
            message.data['message'] ??
            '')
        .toString();

    // Make id stable-ish but unique enough.
    final base = DateTime.now().millisecondsSinceEpoch;
    final id = base ^ Random().nextInt(1 << 20);

    const androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: 'ReelBharat notifications',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
      enableVibration: true,
      playSound: true,
      channelShowBadge: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _local.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }
}
