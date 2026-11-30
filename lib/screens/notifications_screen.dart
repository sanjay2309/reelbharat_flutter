import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../providers/auth_provider.dart';
import '../models/notification_model.dart';
import '../utils/date_format_utils.dart';
import '../providers/notifications_provider.dart';
import '../utils/home_navigation.dart';
import 'chat_detail_screen.dart';
import 'listing_detail_screen.dart';

/// Icon + color from notification message (message-based fallback).
({IconData icon, Color color}) _iconForNotification(String message) {
  final m = message.toLowerCase();
  if (m.contains('message') || m.contains('replied') || m.contains('chat')) {
    return (icon: Icons.chat_bubble_outline_rounded, color: AppColors.primary);
  }
  if (m.contains('view') || m.contains('listing') || m.contains('trending')) {
    return (icon: Icons.sell_outlined, color: const Color(0xFF10B981));
  }
  if (m.contains('boost') || m.contains('expir')) {
    return (icon: Icons.bolt_outlined, color: const Color(0xFFF59E0B));
  }
  if (m.contains('saved') || m.contains('save')) {
    return (
      icon: Icons.favorite_outline_rounded,
      color: const Color(0xFF10B981),
    );
  }
  if (m.contains('profile') || m.contains('updated')) {
    return (icon: Icons.person_outline_rounded, color: AppColors.primary);
  }
  if (m.contains('subscription') || m.contains('activated')) {
    return (icon: Icons.credit_card_rounded, color: const Color(0xFF8B5CF6));
  }
  return (icon: Icons.notifications_outlined, color: AppColors.primary);
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String? _fetchedUserId;
  bool _markingAll = false;

  int _asInt(String? s) => int.tryParse((s ?? '').trim()) ?? 0;

  Widget _leadingForNotification(
    BuildContext context, {
    required NotificationModel n,
    required IconData fallbackIcon,
    required Color fallbackColor,
  }) {
    final type = (n.type ?? '').trim().toLowerCase();
    final img = (type == 'reel'
            ? (n.reelThumb ?? '')
            : (type == 'chat' ? (n.profilePhoto ?? '') : ''))
        .trim();
    if (img.isEmpty) {
      return Container(
        width: 40.w,
        height: 40.w,
        decoration: BoxDecoration(
          color: fallbackColor.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: Icon(fallbackIcon, size: 20.sp, color: fallbackColor),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12.r),
      child: SizedBox(
        width: 40.w,
        height: 40.w,
        child: CachedNetworkImage(
          imageUrl: img,
          fit: BoxFit.cover,
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          placeholder: (_, __) => Container(
            color: fallbackColor.withValues(alpha: 0.12),
            child: Icon(fallbackIcon, size: 18.sp, color: fallbackColor),
          ),
          errorWidget: (_, __, ___) => Container(
            color: fallbackColor.withValues(alpha: 0.12),
            child: Icon(fallbackIcon, size: 18.sp, color: fallbackColor),
          ),
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.read<AuthProvider>().user?.id;
    if (userId != null && userId.isNotEmpty && _fetchedUserId != userId) {
      _fetchedUserId = userId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final id = context.read<AuthProvider>().user?.id;
        if (id == null || id.isEmpty || id != userId) return;
        context.read<NotificationsProvider>().load(id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final notificationsProvider = context.watch<NotificationsProvider>();
    final notifications = notificationsProvider.notifications;
    final loading = notificationsProvider.loading;
    return PopScope(
      // Poppable whenever a screen is below: iOS's edge swipe needs
      // that, and Android's Back then pops just as the handler would.
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        goBackOrHome(context);
      },
      child: Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: MobileLayout(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 16.h),
                  child: Row(
                    children: [
                      BackButtonApp(onPressed: () => goBackOrHome(context)),
                      SizedBox(width: 12.w),
                      Text(
                        'Notifications',
                        style: TextStyle(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w700,
                          color: context.themeFg,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: loading ||
                                notifications.isEmpty ||
                                _markingAll ||
                                notificationsProvider.unreadCount <= 0
                            ? null
                            : () async {
                                setState(() => _markingAll = true);
                                final ok = await context
                                    .read<NotificationsProvider>()
                                    .markReadAll();
                                if (!mounted) return;
                                setState(() => _markingAll = false);
                                if (!ok) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Could not mark all read'),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                        child: Text(
                          _markingAll ? 'Marking…' : 'Mark all read',
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: loading
                      ? Center(
                          child: SizedBox(
                            width: 32.w,
                            height: 32.w,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      : notifications.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.notifications_none_rounded,
                                size: 48.sp,
                                color: context.themeMutedFg,
                              ),
                              SizedBox(height: 12.h),
                              Text(
                                'No notifications yet',
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: context.themeMutedFg,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.zero,
                          itemCount: notifications.length,
                          itemBuilder: (_, i) {
                            final n = notifications[i];
                            final style = _iconForNotification(n.message);
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  onTap: () async {
                                    // Mark read (best-effort) then navigate based on type.
                                    if (!n.isRead) {
                                      await context
                                          .read<NotificationsProvider>()
                                          .markReadSingle(n.id);
                                    }

                                    final type =
                                        (n.type ?? '').trim().toLowerCase();
                                    if (type == 'chat') {
                                      final reelId = _asInt(n.reelId);
                                      final receiverId = _asInt(n.senderId);
                                      final conversationId =
                                          _asInt(n.conversationId);
                                      if (reelId > 0 && receiverId > 0) {
                                        Get.to(
                                          () => ChatDetailScreen(
                                            reelId: reelId,
                                            receiverId: receiverId,
                                            conversationId: conversationId > 0
                                                ? conversationId
                                                : null,
                                            receiverName: (n.fullName ?? '')
                                                    .trim()
                                                    .isNotEmpty
                                                ? n.fullName!.trim()
                                                : null,
                                            reelTitle: (n.reelTitle ?? '')
                                                    .trim()
                                                    .isNotEmpty
                                                ? n.reelTitle!.trim()
                                                : null,
                                          ),
                                        );
                                        return;
                                      }
                                    } else if (type == 'reel') {
                                      final rid = (n.reelId ?? '').trim();
                                      if (rid.isNotEmpty) {
                                        Get.to(
                                          () => ListingDetailScreen(
                                            id: rid,
                                            title: n.reelTitle,
                                            thumbnailUrl: n.reelThumb,
                                          ),
                                        );
                                        return;
                                      }
                                    }

                                    // Fallback: open reel detail if reel_id exists.
                                    final rid = (n.reelId ?? '').trim();
                                    if (rid.isNotEmpty) {
                                      Get.to(
                                        () => ListingDetailScreen(
                                          id: rid,
                                          title: n.reelTitle,
                                          thumbnailUrl: n.reelThumb,
                                        ),
                                      );
                                    }
                                  },
                                  child: AnimatedContainer(
                                    duration:
                                        const Duration(milliseconds: 200),
                                    color: n.isRead
                                        ? Colors.transparent
                                        : AppColors.primary.withValues(
                                            alpha: 0.06,
                                          ),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 24.w,
                                      vertical: 16.h,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            _leadingForNotification(
                                              context,
                                              n: n,
                                              fallbackIcon: style.icon,
                                              fallbackColor: style.color,
                                            ),
                                            if (!n.isRead)
                                              Positioned(
                                                right: -2,
                                                top: -2,
                                                child: Container(
                                                  width: 10.w,
                                                  height: 10.w,
                                                  decoration:
                                                      const BoxDecoration(
                                                    color:
                                                        AppColors.destructive,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        SizedBox(width: 12.w),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if ((n.title ?? '')
                                                  .trim()
                                                  .isNotEmpty) ...[
                                                Text(
                                                  n.title!.trim(),
                                                  style: TextStyle(
                                                    fontSize: 13.sp,
                                                    fontWeight:
                                                        FontWeight.w800,
                                                    color: context.themeFg,
                                                  ),
                                                ),
                                                SizedBox(height: 2.h),
                                              ],
                                              Text(
                                                n.message,
                                                style: TextStyle(
                                                  fontSize: 14.sp,
                                                  fontWeight: n.isRead
                                                      ? FontWeight.w500
                                                      : FontWeight.w700,
                                                  color: context.themeFg,
                                                ),
                                              ),
                                              if (n.fullName != null &&
                                                  n.fullName!
                                                      .trim()
                                                      .isNotEmpty) ...[
                                                SizedBox(height: 2.h),
                                                Text(
                                                  n.fullName!.trim(),
                                                  style: TextStyle(
                                                    fontSize: 12.sp,
                                                    color:
                                                        context.themeMutedFg,
                                                  ),
                                                ),
                                              ],
                                              SizedBox(height: 4.h),
                                              Text(
                                                formatTimeAgo(n.createdDate),
                                                style: TextStyle(
                                                  fontSize: 10.sp,
                                                  color: context.themeMutedFg
                                                      .withValues(alpha: 0.6),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (i < notifications.length - 1)
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: context.themeOutline,
                                    indent: 76.w,
                                    endIndent: 24.w,
                                  ),
                              ],
                            );
                          },
                        ),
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
