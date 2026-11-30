import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../models/chat_model.dart';
import '../services/api_service.dart';
import '../services/blocked_users_service.dart';
import 'chat_detail_screen.dart';
import 'dashboard_screen.dart';

String _inboxLastMessageTimeLabel(String iso) {
  final s = iso.trim();
  if (s.isEmpty) return '';
  try {
    final dt = DateTime.parse(s).toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(dt.year, dt.month, dt.day);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    if (msgDay == today) return '$h:$m';
    if (msgDay == today.subtract(const Duration(days: 1))) {
      return 'Yesterday';
    }
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  } catch (_) {
    return '';
  }
}

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({
    super.key,
    this.embedInDashboard = false,
    this.onSwitchTab,
  });

  final bool embedInDashboard;
  final ValueChanged<int>? onSwitchTab;

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  /// One borderless rounded shape reused for every TextField state.
  static final OutlineInputBorder _searchBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide.none,
  );

  bool _loading = false;
  String _error = '';
  bool _searching = false;
  String _query = '';
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  List<
    ({
      int conversationId,
      int reelId,
      String reelTitle,
      String reelThumb,
      int otherUserId,
      String otherUserName,
      String otherUserPhoto,
      String lastMessage,
      String lastMessageAt,
      int unreadCount,
      String createdDate,
    })
  >
  _inbox = const [];

  @override
  void initState() {
    super.initState();
    BlockedUsersService.instance.addListener(_onBlockListChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// [silent]: when true, keeps the list visible (no full-screen loader) — use after returning from chat.
  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      if (_loading) return;
      setState(() {
        _loading = true;
        _error = '';
      });
    }
    try {
      final res = await ApiService.getChatConversations(page: 1, limit: 50);
      if (!mounted) return;
      setState(() => _inbox = res.conversations);
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    BlockedUsersService.instance.removeListener(_onBlockListChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onBlockListChanged() {
    if (mounted) setState(() {});
  }

  /// Conversations matching the query — by person, message text or reel title.
  List<
    ({
      int conversationId,
      int reelId,
      String reelTitle,
      String reelThumb,
      int otherUserId,
      String otherUserName,
      String otherUserPhoto,
      String lastMessage,
      String lastMessageAt,
      int unreadCount,
      String createdDate,
    })
  >
  get _visibleInbox {
    final q = _query.trim().toLowerCase();
    // Blocked accounts leave the inbox entirely, so a blocked user cannot reach
    // you here (App Store Review Guideline 1.2).
    final base = _inbox
        .where(
          (c) => !BlockedUsersService.instance.isBlocked(
            c.otherUserId.toString(),
          ),
        )
        .toList(growable: false);
    if (q.isEmpty) return base;
    return base.where((c) {
      final name = c.otherUserName.trim().isNotEmpty
          ? c.otherUserName
          : 'User ${c.otherUserId}';
      return name.toLowerCase().contains(q) ||
          c.lastMessage.toLowerCase().contains(q) ||
          c.reelTitle.toLowerCase().contains(q);
    }).toList(growable: false);
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _searchController.clear();
        _query = '';
      }
    });
    if (_searching) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _searchFocusNode.requestFocus(),
      );
    } else {
      _searchFocusNode.unfocus();
    }
  }

  void _onBack(BuildContext context) {
    // Back closes the search first, like every other search UI.
    if (_searching) {
      _toggleSearch();
      return;
    }
    if (widget.embedInDashboard && widget.onSwitchTab != null) {
      widget.onSwitchTab!(0);
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Get.offAll(() => const DashboardScreen(initialIndex: 0));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _onBack(context);
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Center(
            child: MobileLayout(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(24.w, 8.h, 24.w, 4.h),
                    child: Row(
                      children: [
                        BackButtonApp(onPressed: () => _onBack(context)),
                        SizedBox(width: 12.w),
                        if (_searching) ...[
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocusNode,
                              textInputAction: TextInputAction.search,
                              textAlignVertical: TextAlignVertical.center,
                              cursorColor: AppColors.primary,
                              onChanged: (v) => setState(() => _query = v),
                              style: TextStyle(
                                fontSize: 14.sp,
                                color: context.themeFg,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search messages',
                                hintStyle: TextStyle(
                                  fontSize: 14.sp,
                                  color: context.themeMutedFg,
                                ),
                                filled: true,
                                fillColor: AppColors.muted,
                                isDense: true,
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  size: 18.sp,
                                  color: context.themeMutedFg,
                                ),
                                prefixIconConstraints: BoxConstraints(
                                  minWidth: 38.w,
                                  minHeight: 20.w,
                                ),
                                // Every state gets the same borderless pill —
                                // otherwise the focused state falls back to the
                                // theme's outline and draws an orange ring.
                                contentPadding: EdgeInsets.fromLTRB(
                                  0,
                                  10.h,
                                  12.w,
                                  10.h,
                                ),
                                border: _searchBorder,
                                enabledBorder: _searchBorder,
                                focusedBorder: _searchBorder,
                                disabledBorder: _searchBorder,
                                errorBorder: _searchBorder,
                                focusedErrorBorder: _searchBorder,
                              ),
                            ),
                          ),
                          SizedBox(width: 8.w),
                        ] else ...[
                          Text(
                            'Messages',
                            style: TextStyle(
                              fontSize: 20.sp,
                              fontWeight: FontWeight.w700,
                              color: context.themeFg,
                            ),
                          ),
                          const Spacer(),
                        ],
                        InkWell(
                          onTap: _toggleSearch,
                          borderRadius: BorderRadius.circular(12.r),
                          child: Container(
                            width: 40.w,
                            height: 40.w,
                            decoration: BoxDecoration(
                              color: AppColors.muted,
                              borderRadius: BorderRadius.circular(12.r),
                            ),
                            child: Icon(
                              _searching
                                  ? Icons.close_rounded
                                  : Icons.search_rounded,
                              size: 20.sp,
                              color: context.themeMutedFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _loading
                        ? Center(
                            child: CircularProgressIndicator(
                              color: AppColors.primary,
                            ),
                          )
                        : (_error.isNotEmpty)
                        ? Center(
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24.w),
                              child: Text(
                                'Could not load inbox.\n$_error',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: context.themeMutedFg),
                              ),
                            ),
                          )
                        : (_visibleInbox.isEmpty)
                        ? Center(
                            child: Text(
                              // An empty inbox is not a failed search — say so,
                              // otherwise "no match" reads like the search broke.
                              _inbox.isEmpty
                                  ? 'No messages yet.\nChats start when you '
                                        'contact someone about their reel.'
                                  : 'No chats match "${_query.trim()}"',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: context.themeMutedFg),
                            ),
                          )
                        : ListView.separated(
                            padding: EdgeInsets.fromLTRB(24.w, 0, 24.w, 12.h),
                            itemCount: _visibleInbox.length,
                            separatorBuilder: (context, index) => Divider(
                              height: 1,
                              thickness: 1,
                              color: context.themeOutline,
                            ),
                            itemBuilder: (_, i) {
                              final chat = _visibleInbox[i];
                              final name = chat.otherUserName.trim().isNotEmpty
                                  ? chat.otherUserName.trim()
                                  : 'User ${chat.otherUserId}';
                              final lastRaw = chat.lastMessage.trim();
                              final last = lastRaw.isEmpty
                                  ? ' '
                                  : (isImageMessageText(lastRaw)
                                        ? 'Photo'
                                        : lastRaw);
                              final reelTitle = chat.reelTitle.trim();
                              final photo = chat.otherUserPhoto.trim();
                              final unread = chat.unreadCount;
                              final timeLabel = _inboxLastMessageTimeLabel(
                                chat.lastMessageAt,
                              );
                              final unreadLabel = unread > 99
                                  ? '99+'
                                  : unread.toString();
                              return ListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                minLeadingWidth: 44.w,
                                horizontalTitleGap: 10.w,
                                onTap: () {
                                  Get.to(
                                    () => ChatDetailScreen(
                                      reelId: chat.reelId,
                                      receiverId: chat.otherUserId,
                                      conversationId: chat.conversationId,
                                      receiverName: name,
                                      reelTitle: chat.reelTitle,
                                    ),
                                  )?.then((_) {
                                    if (mounted) _load(silent: true);
                                  });
                                },
                                contentPadding: EdgeInsets.symmetric(
                                  vertical: 16.h,
                                ),
                                leading: ClipOval(
                                  child: SizedBox(
                                    width: 48.w,
                                    height: 48.w,
                                    child: photo.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: photo,
                                            fit: BoxFit.cover,
                                            fadeInDuration: Duration.zero,
                                            fadeOutDuration: Duration.zero,
                                            placeholder: (context, url) =>
                                                _avatarFallback(name),
                                            errorWidget:
                                                (context, url, error) =>
                                                    _avatarFallback(name),
                                          )
                                        : _avatarFallback(name),
                                  ),
                                ),
                                isThreeLine: reelTitle.isNotEmpty,
                                title: Text(
                                  name,
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                    color: context.themeFg,
                                  ),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (reelTitle.isNotEmpty)
                                      Padding(
                                        padding: EdgeInsets.only(bottom: 2.h),
                                        child: Text(
                                          reelTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.sp,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    Text(
                                      last.trim().isEmpty ? ' ' : last,
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        color: context.themeMutedFg,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                                trailing: (timeLabel.isNotEmpty || unread > 0)
                                    ? SizedBox(
                                        width: 86.w,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (unread > 0)
                                              Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 7.w,
                                                  vertical: 2.h,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.primary,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Text(
                                                  unreadLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: AppColors
                                                        .primaryForeground,
                                                    fontSize: 11.sp,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            if (unread > 0 &&
                                                timeLabel.isNotEmpty)
                                              SizedBox(width: 6.w),
                                            if (timeLabel.isNotEmpty)
                                              Flexible(
                                                child: Text(
                                                  timeLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11.sp,
                                                    fontWeight: FontWeight.w600,
                                                    color: context.themeMutedFg,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      )
                                    : null,
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ), // Scaffold
    ); // PopScope
  }
}

Widget _avatarFallback(String name) {
  final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';
  return Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.primary, AppColors.primary],
      ),
      shape: BoxShape.circle,
    ),
    child: Center(
      child: Text(
        initial,
        style: TextStyle(
          fontSize: 16.sp,
          fontWeight: FontWeight.w700,
          color: AppColors.primaryForeground,
        ),
      ),
    ),
  );
}
