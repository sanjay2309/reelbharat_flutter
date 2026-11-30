import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../models/chat_model.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../services/chat_socket_service.dart';
import '../services/blocked_users_service.dart';
import '../utils/home_navigation.dart';

class ChatDetailScreen extends StatefulWidget {
  const ChatDetailScreen({
    super.key,
    required this.reelId,
    required this.receiverId,
    this.conversationId,
    this.receiverName,
    this.reelTitle,
  });

  final int reelId;
  final int receiverId;
  final int? conversationId;
  final String? receiverName;
  final String? reelTitle;

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen>
    with WidgetsBindingObserver {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  bool _loading = true;
  String _error = '';
  int? _conversationId;
  List<ChatMessage> _messages = const [];
  ChatPagination? _pagination;
  bool _loadingMore = false;
  bool _sending = false;
  bool _sendingImage = false;
  final ImagePicker _imagePicker = ImagePicker();
  int _page = 1;
  static const int _limit = 10;

  ChatSocketService? _chatSocket;
  Timer? _typingDebounce;
  Timer? _typingIdle;
  Timer? _olderPageDebounce;
  bool _peerTyping = false;
  String _receiverPhone = '';

  String _myUserIdRaw(AuthProvider auth) => (auth.user?.id ?? '').trim();

  /// Matches server/socket numeric ids (e.g. `25`, `25.0` strings).
  int _myUserIdInt(AuthProvider auth) {
    final raw = _myUserIdRaw(auth);
    if (raw.isEmpty) return 0;
    final i = int.tryParse(raw);
    if (i != null && i > 0) return i;
    final d = double.tryParse(raw);
    if (d != null) return d.round();
    return 0;
  }

  /// Right (outgoing) when [ChatMessage.senderId] matches app user; else left (incoming).
  bool _isMyMessage(ChatMessage m, AuthProvider auth) {
    final raw = _myUserIdRaw(auth);
    if (raw.isEmpty) return false;
    final me = _myUserIdInt(auth);
    // If we can't reliably resolve IDs, never treat it as "my" message.
    if (me <= 0) return false;
    if (m.senderId <= 0) return false;
    if (m.senderId == me) return true;
    return m.senderId.toString() == raw ||
        m.senderId.toString() == me.toString();
  }

  @override
  void initState() {
    super.initState();
    _conversationId = widget.conversationId;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // iOS suspends the app and its socket in the background; whatever arrived
    // meanwhile would otherwise appear only after reopening the chat.
    if (state == AppLifecycleState.resumed) unawaited(_catchUpNewest());
  }

  /// Adds the newest messages from the server that this screen has not seen.
  /// [_onSocketMessage] skips known ids and swaps in confirmed sends.
  Future<void> _catchUpNewest() async {
    final cid = _conversationId ?? 0;
    if (cid <= 0 || _loading) return;
    try {
      final res = await ApiService.getChatMessages(
        conversationId: cid,
        page: 1,
        limit: _limit,
      );
      if (!mounted) return;
      final newest = List<ChatMessage>.from(res.messages)
        ..sort(_compareMessagesChronological);
      final before = _messages.length;
      for (final m in newest) {
        _onSocketMessage(m);
      }
      // Missed messages were appended after any that arrived live meanwhile.
      if (mounted && _messages.length != before) {
        setState(() {
          _messages = List<ChatMessage>.from(_messages)
            ..sort(_compareMessagesChronological);
        });
      }
    } catch (e) {
      debugPrint('[chat] catch-up failed: $e');
    }
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      var startError = '';
      final hasConv =
          widget.conversationId != null && widget.conversationId! > 0;
      if (hasConv) {
        _conversationId = widget.conversationId;
      } else if (widget.reelId <= 0 || widget.receiverId <= 0) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error =
                'Chat is not available. Open from a listing or wait for inbox sync.';
          });
        }
        return;
      } else if (_conversationId == null || _conversationId! <= 0) {
        final started = await ApiService.startConversation(
          reelId: widget.reelId,
          receiverId: widget.receiverId,
        );
        if (!mounted) return;
        _conversationId = started.conversation?.id;
        startError = started.message;
      }

      final cid = _conversationId ?? 0;
      if (cid <= 0) {
        if (mounted) {
          setState(() {
            _loading = false;
            // Show the server's reason (e.g. own reel) when it gave one.
            _error = startError.isNotEmpty
                ? startError
                : 'Could not start conversation';
          });
        }
        return;
      }

      _page = 1;
      final res = await ApiService.getChatMessages(
        conversationId: cid,
        page: _page,
        limit: _limit,
      );
      if (!mounted) return;
      final initial = List<ChatMessage>.from(res.messages)
        ..sort(_compareMessagesChronological);
      // Use mobile_no from other_user in the response directly.
      final mobileFromResponse = res.otherUserMobile.trim();
      setState(() {
        _messages = initial;
        _pagination = res.pagination;
        _loading = false;
        if (mobileFromResponse.isNotEmpty) {
          _receiverPhone = mobileFromResponse;
        }
      });

      _attachChatSocket();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _loadReceiverPhoneBestEffort() async {
    if (!mounted) return;
    if (widget.reelId <= 0 || widget.receiverId <= 0) return;
    try {
      final d = await ApiService.getReelDetail(
        widget.reelId.toString(),
        userId: widget.receiverId.toString(),
      );
      if (!mounted) return;
      final phone = (d?.mobileNo ?? '').trim().replaceAll(RegExp(r'[^\d+]'), '');
      if (phone.isEmpty) return;
      setState(() => _receiverPhone = phone);
    } catch (_) {
      // Ignore; call remains disabled.
    }
  }

  /// Blocks the person on the other side of this conversation, then leaves the
  /// thread. Their reels drop out of the feed and this conversation disappears
  /// from the chat list (App Store Review Guideline 1.2).
  Future<void> _blockUser() async {
    final id = widget.receiverId;
    if (id <= 0) return;
    final who = (widget.receiverName ?? '').trim().isEmpty
        ? 'this user'
        : widget.receiverName!.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: dctx.themeSurface,
        title: Text('Block $who?', style: TextStyle(color: dctx.themeFg)),
        content: Text(
          'You will stop seeing their reels and this chat will be hidden. '
          'You can undo this from Settings > Blocked Accounts.',
          style: TextStyle(color: dctx.themeMutedFg),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            child: Text('Block', style: TextStyle(color: AppColors.destructive)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await BlockedUsersService.instance.block(
      id.toString(),
      name: (widget.receiverName ?? '').trim(),
    );
    if (!mounted) return;
    goBackOrHome(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Blocked $who'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Reports the person on the other side of this conversation to our
  /// moderators (App Store Review Guideline 1.2). The backend saves it as a
  /// support ticket; blocking stays a separate menu choice.
  Future<void> _reportUser() async {
    final id = widget.receiverId;
    if (id <= 0) return;
    final who = (widget.receiverName ?? '').trim().isEmpty
        ? 'this user'
        : widget.receiverName!.trim();
    final cid = _conversationId;
    final result = await showModalBottomSheet<({bool success, String message})>(
      context: context,
      isScrollControlled: true,
      // Drag-to-dismiss bypasses the sheet's PopScope and would drop the
      // confirmation while a report is sending.
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReportUserSheet(
        who: who,
        onSubmit: (reason, details) => ApiService.reportUser(
          reportedUserId: id,
          reason: reason,
          description: details,
          conversationId: cid,
          reelId: widget.reelId > 0 ? widget.reelId : null,
        ),
      ),
    );
    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.message.isNotEmpty
              ? result.message
              : (result.success
                    ? 'Report sent. Our team will review it within 24 hours.'
                    : 'Could not send your report. Please try again.'),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: result.success ? Colors.green : Colors.red,
      ),
    );
  }

  Future<void> _callReceiver() async {
    final raw = _receiverPhone.trim();
    if (raw.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Phone number not available'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final tel = raw.length == 10
        ? 'tel:+91$raw'
        : raw.startsWith('+')
            ? 'tel:$raw'
            : 'tel:+91$raw';
    final uri = Uri.parse(tel);
    final ok = await canLaunchUrl(uri);
    if (!ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open dialer'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _attachChatSocket() {
    final cid = _conversationId ?? 0;
    final auth = context.read<AuthProvider>();
    final meId = _myUserIdInt(auth);
    _chatSocket?.dispose();
    _chatSocket = null;
    if (cid <= 0 || meId <= 0) return;
    var connects = 0;
    _chatSocket = ChatSocketService.connect(
      conversationId: cid,
      currentUserId: meId,
      onMessage: _onSocketMessage,
      // Every connect after the first is a reconnect: fetch what was missed.
      onConnected: () {
        if (++connects > 1 && mounted) unawaited(_catchUpNewest());
      },
      onMessagesRead: (readBy, count) {
        if (!mounted) return;
        if (readBy == meId) return; // I marked read; my outgoing ticks unchanged
        setState(() {
          _messages = _messages
              .map(
                (m) => (m.senderId == meId && !m.isRead)
                    ? ChatMessage(
                        id: m.id,
                        conversationId: m.conversationId,
                        senderId: m.senderId,
                        message: m.message,
                        isRead: true,
                        createdDate: m.createdDate,
                      )
                    : m,
              )
              .toList(growable: false);
        });
      },
      onPeerTyping: (v) {
        if (mounted) setState(() => _peerTyping = v);
      },
    );
    // Backend doc: existing conversations are auto-joined on connect, but calling is safe.
    _chatSocket?.emitJoinConversation();
  }

  void _onSocketMessage(ChatMessage msg) {
    if (!mounted) return;
    final cid = _conversationId ?? 0;
    if (cid > 0 && msg.conversationId > 0 && msg.conversationId != cid) {
      return;
    }
    final auth = context.read<AuthProvider>();
    if (msg.id > 0 && _messages.any((x) => x.id == msg.id)) return;

    setState(() {
      final list = List<ChatMessage>.from(_messages);
      if (msg.id > 0 && _isMyMessage(msg, auth)) {
        final idx = list.indexWhere(
          (x) =>
              x.id == 0 &&
              _isMyMessage(x, auth) &&
              x.message.trim() == msg.message.trim(),
        );
        if (idx >= 0) {
          list[idx] = msg;
          _messages = list;
          return;
        }
      }
      list.add(msg);
      _messages = list;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _flushTyping() {
    _typingDebounce?.cancel();
    _typingIdle?.cancel();
    if (_chatSocket?.isConnected == true) {
      _chatSocket!.emitStopTyping();
    }
  }

  /// After send, keep keyboard open and pin the list to the newest message
  /// (needs extra frames while viewInsets / list height settle).
  void _scrollToLastMessage() {
    void jump() {
      if (!mounted || !_scrollController.hasClients) return;
      final pos = _scrollController.position;
      pos.jumpTo(pos.maxScrollExtent);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      jump();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        jump();
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          if (mounted) jump();
        });
      });
    });
  }

  void _onComposerChanged() {
    if (_chatSocket?.isConnected != true) return;
    final cid = _conversationId ?? 0;
    if (cid <= 0 || _loading || _error.isNotEmpty) return;
    _typingDebounce?.cancel();
    _typingDebounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || _chatSocket?.isConnected != true) return;
      _chatSocket!.emitTyping();
      _typingIdle?.cancel();
      _typingIdle = Timer(const Duration(seconds: 3), () {
        if (!mounted || _chatSocket?.isConnected != true) return;
        _chatSocket!.emitStopTyping();
      });
    });
  }

  /// Pick an image, upload it, then send the hosted URL as the message.
  Future<void> _pickAndSendImage() async {
    if (_sendingImage || _sending) return;
    final cid = _conversationId ?? 0;
    if (cid <= 0) {
      _showSnack('Chat is not ready yet. Please wait a moment.');
      return;
    }

    XFile? picked;
    try {
      picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1600,
      );
    } catch (e) {
      _showSnack('Could not open gallery: $e');
      return;
    }
    if (picked == null) return;

    setState(() => _sendingImage = true);
    try {
      final upload = await ApiService.uploadChatImage(picked.path);
      if (!mounted) return;
      if (upload.url.isEmpty) {
        _showSnack(upload.message.isNotEmpty ? upload.message : 'Upload failed');
        return;
      }
      await _sendMessageText(upload.url);
    } finally {
      if (mounted) setState(() => _sendingImage = false);
    }
  }

  /// Full-screen preview of a sent/received image, pinch to zoom.
  void _openImageViewer(String url) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) => GestureDetector(
        onTap: () => Navigator.of(dialogContext).pop(),
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4,
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.contain,
                  placeholder: (context, _) => const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                  errorWidget: (context, _, __) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white54,
                    size: 48,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 40.h,
              right: 16.w,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  /// Sends whatever the composer holds.
  Future<void> _sendMessage() =>
      _sendMessageText(_textController.text.trim(), fromComposer: true);

  /// Shared send path for typed text and for image URLs from the picker.
  /// [fromComposer] decides whether the input box gets cleared.
  Future<void> _sendMessageText(
    String text, {
    bool fromComposer = false,
  }) async {
    final cid = _conversationId ?? 0;
    if (text.isEmpty || cid <= 0 || _sending) return;

    _flushTyping();

    final socket = _chatSocket;
    if (socket != null && socket.isConnected) {
      setState(() => _sending = true);
      final auth = context.read<AuthProvider>();
      final meId = _myUserIdInt(auth);
      final optimistic = ChatMessage(
        id: 0,
        conversationId: cid,
        senderId: meId,
        message: text,
        isRead: false,
        createdDate: DateTime.now().toUtc().toIso8601String(),
      );
      if (fromComposer) _textController.clear();
      setState(() {
        _messages = [..._messages, optimistic];
        _sending = false;
      });
      socket
          .emitSendMessageAck(
            message: text,
            receiverId: widget.receiverId > 0 ? widget.receiverId : null,
            reelId: widget.reelId > 0 ? widget.reelId : null,
          )
          .then((acked) async {
        if (!mounted) return;
        if (acked != null) {
          _onSocketMessage(acked);
          return;
        }
        // No ack can also mean it timed out after the server stored it. A
        // stored copy found here replaces the bubble, so it is not offered
        // for a duplicate resend.
        await _catchUpNewest();
        if (!mounted) return;
        // Not sent. If the bubble is still the unconfirmed one (no broadcast
        // replaced it), take it back out and return the text to the composer.
        if (!_messages.any((x) => identical(x, optimistic))) return;
        setState(() {
          _messages = _messages.where((x) => !identical(x, optimistic)).toList();
        });
        if (fromComposer && _textController.text.isEmpty) {
          _textController.text = text;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Message not sent. Please try again.')),
        );
      });
      _scrollToLastMessage();
      return;
    }

    setState(() => _sending = true);
    try {
      final sent = await ApiService.sendChatMessage(
        conversationId: cid,
        message: text,
        receiverId: widget.receiverId > 0 ? widget.receiverId : null,
        reelId: widget.reelId > 0 ? widget.reelId : null,
      );
      if (!mounted) return;
      if (sent != null) {
        if (fromComposer) _textController.clear();
        setState(() {
          _messages = [..._messages, sent];
          _sending = false;
        });
        _scrollToLastMessage();
      } else {
        setState(() => _sending = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not send message. Try again.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not send message.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  bool _hasMorePages(ChatPagination? p) {
    if (p == null) return false;
    if (p.hasMore) return true;
    final tp = p.totalPages;
    if (tp > 0 && _page < tp) return true;
    return false;
  }

  int _compareMessagesChronological(ChatMessage a, ChatMessage b) {
    if (a.createdDate.isNotEmpty && b.createdDate.isNotEmpty) {
      try {
        final c = DateTime.parse(a.createdDate)
            .compareTo(DateTime.parse(b.createdDate));
        if (c != 0) return c;
      } catch (_) {}
    }
    return a.id.compareTo(b.id);
  }

  /// Older API pages are merged **above** current (WhatsApp-style). Dedupes by id.
  List<ChatMessage> _mergeOlderPage(List<ChatMessage> older, List<ChatMessage> current) {
    final seen = <int>{};
    for (final m in current) {
      if (m.id > 0) seen.add(m.id);
    }
    final prepend = <ChatMessage>[];
    for (final m in older) {
      if (m.id > 0 && seen.contains(m.id)) continue;
      if (m.id > 0) seen.add(m.id);
      prepend.add(m);
    }
    final merged = [...prepend, ...current];
    merged.sort(_compareMessagesChronological);
    return merged;
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    final cid = _conversationId ?? 0;
    if (cid <= 0) return;
    if (!_hasMorePages(_pagination)) return;

    final sc = _scrollController;
    final prevMax = sc.hasClients ? sc.position.maxScrollExtent : null;
    final prevPixels = sc.hasClients ? sc.position.pixels : null;

    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final res = await ApiService.getChatMessages(
        conversationId: cid,
        page: next,
        limit: _limit,
      );
      if (!mounted) return;
      setState(() {
        _pagination = res.pagination ?? _pagination;
        if (res.messages.isNotEmpty) {
          _page = next;
          _messages = _mergeOlderPage(res.messages, _messages);
        }
      });
      if (res.messages.isNotEmpty &&
          prevMax != null &&
          prevPixels != null) {
        final anchorMax = prevMax;
        final anchorPixels = prevPixels;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !sc.hasClients) return;
          double targetForExtent(double maxExtent) {
            final pos = sc.position;
            final delta = maxExtent - anchorMax;
            return (anchorPixels + delta).clamp(
              pos.minScrollExtent,
              pos.maxScrollExtent,
            );
          }
          void jumpSync() {
            if (!sc.hasClients) return;
            sc.jumpTo(targetForExtent(sc.position.maxScrollExtent));
          }
          jumpSync();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !sc.hasClients) return;
            final pos = sc.position;
            final target = targetForExtent(pos.maxScrollExtent);
            final gap = (pos.pixels - target).abs();
            if (gap > 2) {
              sc.animateTo(
                target,
                duration: Duration(
                  milliseconds: gap > 80 ? 120 : 85,
                ),
                curve: Curves.easeOutCubic,
              );
            } else {
              jumpSync();
            }
          });
        });
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String _timeLabel(String iso) {
    try {
      final dt = DateTime.parse(iso).toLocal();
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '$h:$m';
    } catch (_) {
      return '';
    }
  }

  DateTime? _msgLocalDate(ChatMessage m) {
    try {
      return DateTime.parse(m.createdDate).toLocal();
    } catch (_) {
      return null;
    }
  }

  bool _needsDateSeparator(int index) {
    if (_messages.isEmpty || index < 0 || index >= _messages.length) {
      return false;
    }
    if (index == 0) return true;
    final cur = _msgLocalDate(_messages[index]);
    final prev = _msgLocalDate(_messages[index - 1]);
    if (cur == null || prev == null) return false;
    return cur.year != prev.year ||
        cur.month != prev.month ||
        cur.day != prev.day;
  }

  String _daySeparatorText(DateTime dt) {
    final now = DateTime.now();
    final t = DateTime(dt.year, dt.month, dt.day);
    final n = DateTime(now.year, now.month, now.day);
    if (t == n) return 'Today';
    if (t == n.subtract(const Duration(days: 1))) return 'Yesterday';
    final mo = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${dt.day} ${mo[dt.month - 1]} ${dt.year}';
  }

  Color _incomingBubbleColor(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return cs.brightness == Brightness.dark
        ? cs.surfaceContainerHigh
        : AppColors.card;
  }

  Widget _dateChip(BuildContext context, int messageIndex) {
    final dt = _msgLocalDate(_messages[messageIndex]);
    if (dt == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 8.h, bottom: 12.h),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.h),
          decoration: BoxDecoration(
            color: context.themeOutline.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(24.r),
          ),
          child: Text(
            _daySeparatorText(dt),
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.15,
              color: context.themeMutedFg,
            ),
          ),
        ),
      ),
    );
  }

  Widget _peerAvatar(String initial, BuildContext context) {
    return Container(
      width: 34.w,
      height: 34.w,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primary,
            AppColors.primary.withValues(alpha: 0.78),
          ],
        ),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.28),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w800,
          color: AppColors.primaryForeground,
        ),
      ),
    );
  }

  Widget _buildEmptyChat(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 36.w),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: EdgeInsets.all(22.w),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.forum_rounded,
                size: 44.sp,
                color: AppColors.primary.withValues(alpha: 0.9),
              ),
            ),
            SizedBox(height: 20.h),
            Text(
              'Start the conversation',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17.sp,
                fontWeight: FontWeight.w700,
                color: context.themeFg,
                letterSpacing: -0.2,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              'Send a message to connect about this listing.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5.sp,
                height: 1.45,
                color: context.themeMutedFg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _messageBubble(
    BuildContext context,
    ChatMessage m,
    bool isMe,
    String time,
  ) {
    final incomingFg = Theme.of(context).brightness == Brightness.dark
        ? context.themeFg
        : AppColors.foreground;
    final timeStyleMe = TextStyle(
      fontSize: 10.5.sp,
      fontWeight: FontWeight.w500,
      color: AppColors.primaryForeground.withValues(alpha: 0.72),
    );
    final timeStyleThem = TextStyle(
      fontSize: 10.5.sp,
      fontWeight: FontWeight.w500,
      color: context.themeMutedFg,
    );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 11.h),
      constraints: BoxConstraints(maxWidth: 0.72.sw),
      decoration: BoxDecoration(
        gradient: isMe
            ? LinearGradient(
                colors: [
                  AppColors.primary,
                  Color.lerp(AppColors.primary, Colors.black, 0.14) ??
                      AppColors.primary,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: isMe ? null : _incomingBubbleColor(context),
        border: isMe
            ? null
            : Border.all(
                color: context.themeOutline.withValues(alpha: 0.55),
              ),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(18.r),
          topRight: Radius.circular(18.r),
          bottomLeft: Radius.circular(isMe ? 18.r : 5.r),
          bottomRight: Radius.circular(isMe ? 5.r : 18.r),
        ),
        boxShadow: [
          BoxShadow(
            color: isMe
                ? AppColors.primary.withValues(alpha: 0.22)
                : Colors.black.withValues(alpha: 0.05),
            blurRadius: isMe ? 10 : 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isImageMessageText(m.message))
            ClipRRect(
              borderRadius: BorderRadius.circular(12.r),
              child: GestureDetector(
                onTap: () => _openImageViewer(m.message.trim()),
                child: CachedNetworkImage(
                  imageUrl: m.message.trim(),
                  width: 200.w,
                  fit: BoxFit.cover,
                  placeholder: (context, _) => Container(
                    width: 200.w,
                    height: 200.w,
                    color: Colors.black12,
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: 22.w,
                      height: 22.w,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                  errorWidget: (context, _, __) => Container(
                    width: 200.w,
                    height: 120.w,
                    color: Colors.black12,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: isMe ? AppColors.primaryForeground : incomingFg,
                    ),
                  ),
                ),
              ),
            )
          else
            Text(
              m.message,
              style: TextStyle(
                fontSize: 14.5.sp,
                height: 1.38,
                color: isMe ? AppColors.primaryForeground : incomingFg,
              ),
            ),
          if (time.isNotEmpty || isMe) ...[
            SizedBox(height: 7.h),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (time.isNotEmpty)
                  Text(time, style: isMe ? timeStyleMe : timeStyleThem),
                if (isMe) ...[
                  if (time.isNotEmpty) SizedBox(width: 6.w),
                  if (m.id == 0)
                    SizedBox(
                      width: 13.w,
                      height: 13.w,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: AppColors.primaryForeground.withValues(
                          alpha: 0.85,
                        ),
                      ),
                    )
                  else
                    Icon(
                      m.isRead
                          ? Icons.done_all_rounded
                          : Icons.done_rounded,
                      size: 15.sp,
                      color: AppColors.primaryForeground.withValues(
                        alpha: m.isRead ? 0.95 : 0.58,
                      ),
                    ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _typingDots(BuildContext context) {
    Widget dot(int i) {
      final base = Theme.of(context).brightness == Brightness.dark
          ? context.themeFg
          : AppColors.foreground;
      return TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.35, end: 1.0),
        duration: Duration(milliseconds: 420 + i * 120),
        curve: Curves.easeInOut,
        builder: (context, v, _) => Opacity(
          opacity: 0.35 + (v * 0.45),
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 4),
            child: Container(
              width: 7.w,
              height: 7.w,
              margin: EdgeInsets.only(right: i == 2 ? 0 : 5.w),
              decoration: BoxDecoration(
                color: base.withValues(alpha: 0.65),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: _incomingBubbleColor(context),
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(
          color: context.themeOutline.withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [dot(0), dot(1), dot(2)],
      ),
    );
  }

  /// Debounced so scroll events near the top don’t spam [ _loadMore ].
  void _scheduleOlderPageLoad() {
    if (_loadingMore ||
        _loading ||
        _error.isNotEmpty ||
        _messages.isEmpty ||
        !_hasMorePages(_pagination)) {
      return;
    }
    _olderPageDebounce?.cancel();
    _olderPageDebounce = Timer(const Duration(milliseconds: 180), () {
      _olderPageDebounce = null;
      if (mounted) _loadMore();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flushTyping();
    _typingDebounce?.cancel();
    _olderPageDebounce?.cancel();
    _chatSocket?.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final name = (widget.receiverName ?? '').trim().isNotEmpty
        ? widget.receiverName!.trim()
        : 'Chat';
    final reelTitle = (widget.reelTitle ?? '').trim();
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'C';
    return PopScope(
      // Poppable whenever a screen is below: iOS's edge swipe needs
      // that, and Android's Back then pops just as the handler would.
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        goBackOrHome(context);
      },
      child: Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: MobileLayout(
            child: Column(
              children: [
                Material(
                  elevation: 0.5,
                  shadowColor: Colors.black.withValues(alpha: 0.12),
                  color: context.themeSurface,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(8.w, 10.h, 12.w, 10.h),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: context.themeOutline.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        BackButtonApp(onPressed: () => goBackOrHome(context)),
                        SizedBox(width: 4.w),
                        Container(
                          width: 44.w,
                          height: 44.w,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                AppColors.primary,
                                AppColors.primary.withValues(alpha: 0.82),
                              ],
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withValues(alpha: 0.25),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initial,
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryForeground,
                            ),
                          ),
                        ),
                        SizedBox(width: 12.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15.sp,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                  color: context.themeFg,
                                ),
                              ),
                              SizedBox(height: 2.h),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: Text(
                                  _peerTyping
                                      ? 'typing…'
                                      : (reelTitle.isNotEmpty
                                          ? 'Reel: $reelTitle'
                                          : 'Messages'),
                                  key: ValueKey(_peerTyping),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.sp,
                                    fontWeight: FontWeight.w500,
                                    color: _peerTyping
                                        ? AppColors.primary
                                        : context.themeMutedFg,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Material(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14.r),
                          child: InkWell(
                            onTap: _receiverPhone.trim().isEmpty
                                ? null
                                : () => _callReceiver(),
                            borderRadius: BorderRadius.circular(14.r),
                            child: Padding(
                              padding: EdgeInsets.all(10.w),
                              child: Icon(
                                Icons.call_rounded,
                                size: 22.sp,
                                color: _receiverPhone.trim().isEmpty
                                    ? context.themeMutedFg
                                    : AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                        PopupMenuButton<String>(
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 22.sp,
                            color: context.themeMutedFg,
                          ),
                          color: context.themeSurface,
                          onSelected: (v) {
                            if (v == 'report') _reportUser();
                            if (v == 'block') _blockUser();
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem<String>(
                              value: 'report',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.flag_outlined,
                                    size: 18.sp,
                                    color: context.themeFg,
                                  ),
                                  SizedBox(width: 10.w),
                                  Text(
                                    'Report user',
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      color: context.themeFg,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuItem<String>(
                              value: 'block',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.block_rounded,
                                    size: 18.sp,
                                    color: AppColors.destructive,
                                  ),
                                  SizedBox(width: 10.w),
                                  Text(
                                    'Block user',
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      color: AppColors.destructive,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: Theme.of(context).brightness == Brightness.light
                            ? [
                                AppColors.primary.withValues(alpha: 0.04),
                                AppColors.muted.withValues(alpha: 0.35),
                              ]
                            : [
                                context.themeSurface,
                                context.themeSurface
                                    .withValues(alpha: 0.92),
                              ],
                      ),
                    ),
                    child: _loading
                        ? Center(
                            child: SizedBox(
                              width: 28.w,
                              height: 28.w,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColors.primary,
                              ),
                            ),
                          )
                        : (_error.isNotEmpty)
                            ? Center(
                                child: Padding(
                                  padding:
                                      EdgeInsets.symmetric(horizontal: 28.w),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.wifi_tethering_error_rounded,
                                        size: 48.sp,
                                        color: context.themeMutedFg,
                                      ),
                                      SizedBox(height: 14.h),
                                      Text(
                                        _error,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14.sp,
                                          height: 1.45,
                                          color: context.themeMutedFg,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : _messages.isEmpty
                                ? _buildEmptyChat(context)
                                : NotificationListener<ScrollNotification>(
                                    onNotification: (n) {
                                      final m = n.metrics;
                                      if (!m.hasViewportDimension) {
                                        return false;
                                      }
                                      if (_loading ||
                                          _error.isNotEmpty ||
                                          _messages.isEmpty) {
                                        return false;
                                      }
                                      if (!_hasMorePages(_pagination)) {
                                        return false;
                                      }
                                      if (m.pixels > 240) {
                                        _olderPageDebounce?.cancel();
                                        _olderPageDebounce = null;
                                      }
                                      // Older pages: user near top — debounced load.
                                      if (m.pixels <= 160 &&
                                          m.maxScrollExtent > 80) {
                                        _scheduleOlderPageLoad();
                                      }
                                      return false;
                                    },
                                    child: ListView.builder(
                                      controller: _scrollController,
                                      physics: const AlwaysScrollableScrollPhysics(
                                        parent: BouncingScrollPhysics(),
                                      ),
                                      // iOS has no Back key to close the
                                      // keyboard; dragging the thread does.
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior.onDrag,
                                      cacheExtent: 400,
                                      padding: EdgeInsets.fromLTRB(
                                        10.w,
                                        10.h,
                                        10.w,
                                        20.h,
                                      ),
                                      itemCount: (_loadingMore ? 1 : 0) +
                                          _messages.length +
                                          (_peerTyping ? 1 : 0),
                                      itemBuilder: (_, i) {
                                        var row = i;
                                        if (_loadingMore) {
                                          if (row == 0) {
                                            return Padding(
                                              padding: EdgeInsets.symmetric(
                                                vertical: 12.h,
                                              ),
                                              child: Center(
                                                child: SizedBox(
                                                  width: 22.w,
                                                  height: 22.w,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: AppColors.primary,
                                                  ),
                                                ),
                                              ),
                                            );
                                          }
                                          row -= 1;
                                        }

                                        if (_peerTyping &&
                                            row == _messages.length) {
                                          return Padding(
                                            padding: EdgeInsets.only(
                                              top: 4.h,
                                              bottom: 12.h,
                                            ),
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                SizedBox(
                                                  width: 40.w,
                                                  child: _peerAvatar(
                                                    initial,
                                                    context,
                                                  ),
                                                ),
                                                SizedBox(width: 6.w),
                                                Flexible(
                                                  child: _typingDots(context),
                                                ),
                                              ],
                                            ),
                                          );
                                        }

                                        final m = _messages[row];
                                        final isMe =
                                            _isMyMessage(m, auth);
                                        final time =
                                            _timeLabel(m.createdDate);
                                        final prevSameSide = row > 0 &&
                                            _isMyMessage(
                                                  _messages[row - 1],
                                                  auth,
                                                ) ==
                                                isMe;
                                        final gapBottom =
                                            prevSameSide ? 4.h : 12.h;

                                        final bubble = Padding(
                                          padding:
                                              EdgeInsets.only(bottom: gapBottom),
                                          child: _messageBubble(
                                            context,
                                            m,
                                            isMe,
                                            time,
                                          ),
                                        );

                                        if (isMe) {
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_needsDateSeparator(row))
                                                _dateChip(context, row),
                                              Align(
                                                alignment:
                                                    Alignment.centerRight,
                                                child: bubble,
                                              ),
                                            ],
                                          );
                                        }

                                        final showAvatar = !prevSameSide;
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_needsDateSeparator(row))
                                              _dateChip(context, row),
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                SizedBox(
                                                  width: 40.w,
                                                  child: showAvatar
                                                      ? _peerAvatar(
                                                          initial,
                                                          context,
                                                        )
                                                      : const SizedBox
                                                          .shrink(),
                                                ),
                                                SizedBox(width: 6.w),
                                                Flexible(
                                                  child: bubble,
                                                ),
                                              ],
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                  ),
                ),
              Material(
                color: context.themeSurface,
                elevation: 8,
                shadowColor: Colors.black.withValues(alpha: 0.08),
                child: Container(
                  padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 12.h),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: context.themeOutline.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 6.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.light
                            ? AppColors.muted.withValues(alpha: 0.45)
                            : context.themeSurface
                                .withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(28.r),
                        border: Border.all(
                          color: context.themeOutline.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: _sendingImage ? null : _pickAndSendImage,
                              borderRadius: BorderRadius.circular(22.r),
                              child: Padding(
                                padding: EdgeInsets.all(10.w),
                                child: _sendingImage
                                    ? SizedBox(
                                        width: 22.sp,
                                        height: 22.sp,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.primary,
                                        ),
                                      )
                                    : Icon(
                                        Icons.image_outlined,
                                        size: 22.sp,
                                        color: context.themeMutedFg,
                                      ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _textController,
                              enabled: _error.isEmpty && !_loading,
                              textInputAction: TextInputAction.send,
                              minLines: 1,
                              maxLines: 5,
                              onChanged: (_) => _onComposerChanged(),
                              onSubmitted: (_) => _sendMessage(),
                              decoration: InputDecoration(
                                hintText: 'Message',
                                hintStyle: TextStyle(
                                  color: context.themeMutedFg,
                                  fontSize: 15.sp,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8.w,
                                  vertical: 12.h,
                                ),
                              ),
                              style: TextStyle(
                                fontSize: 15.sp,
                                height: 1.35,
                                color: context.themeFg,
                              ),
                            ),
                          ),
                          SizedBox(width: 4.w),
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: (_sending ||
                                      _error.isNotEmpty ||
                                      _loading)
                                  ? null
                                  : _sendMessage,
                              borderRadius: BorderRadius.circular(22.r),
                              child: Ink(
                                width: 44.w,
                                height: 44.w,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      AppColors.primary,
                                      AppColors.primary
                                          .withValues(alpha: 0.88),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primary
                                          .withValues(alpha: 0.35),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: _sending
                                      ? SizedBox(
                                          width: 20.w,
                                          height: 20.w,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color:
                                                AppColors.primaryForeground,
                                          ),
                                        )
                                      : Icon(
                                          Icons.send_rounded,
                                          size: 22.sp,
                                          color: AppColors.primaryForeground,
                                        ),
                                ),
                              ),
                            ),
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
      ),
    ),
      ),
    );
  }
}

/// Bottom sheet for reporting the other person in a chat: a reason, optional
/// details, and a send button that stays busy until the backend answers.
class _ReportUserSheet extends StatefulWidget {
  const _ReportUserSheet({required this.who, required this.onSubmit});

  final String who;
  final Future<({bool success, String message})> Function(
    String reason,
    String details,
  ) onSubmit;

  @override
  State<_ReportUserSheet> createState() => _ReportUserSheetState();
}

class _ReportUserSheetState extends State<_ReportUserSheet> {
  static const List<String> _reasons = <String>[
    'Harassment',
    'Spam',
    'Fraud / Scam',
    'Inappropriate content',
    'Other',
  ];

  final TextEditingController _details = TextEditingController();
  String? _reason;
  bool _sending = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() => _sending = true);
    final result = await widget.onSubmit(reason, _details.text.trim());
    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16.r),
      borderSide: BorderSide(color: context.themeOutline, width: 2),
    );
    // Stays open while sending, so the confirmation is never lost.
    return PopScope(
      canPop: !_sending,
      child: SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          decoration: BoxDecoration(
            color: context.themeSurface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
            border: Border.all(color: context.themeOutline),
          ),
          padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 16.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: context.themeMutedFg.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              SizedBox(height: 14.h),
              Text(
                'Report ${widget.who}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w700,
                  color: context.themeFg,
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                'Our team reviews every report within 24 hours. '
                'They will not know you reported them.',
                style: TextStyle(fontSize: 12.sp, color: context.themeMutedFg),
              ),
              SizedBox(height: 14.h),
              Text(
                'Reason',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: context.themeMutedFg,
                ),
              ),
              SizedBox(height: 6.h),
              Wrap(
                spacing: 8.w,
                runSpacing: 8.h,
                children: [
                  for (final r in _reasons)
                    ChoiceChip(
                      label: Text(r),
                      selected: _reason == r,
                      selectedColor: AppColors.primary.withValues(alpha: 0.15),
                      onSelected: _sending
                          ? null
                          : (_) => setState(() => _reason = r),
                    ),
                ],
              ),
              SizedBox(height: 12.h),
              TextField(
                controller: _details,
                enabled: !_sending,
                maxLines: 3,
                maxLength: 500,
                decoration: InputDecoration(
                  hintText: 'What happened? (optional)',
                  filled: true,
                  fillColor: context.themeSurface,
                  border: outline,
                  enabledBorder: outline,
                  focusedBorder: outline.copyWith(
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 2,
                    ),
                  ),
                ),
                style: TextStyle(fontSize: 14.sp, color: context.themeFg),
              ),
              SizedBox(height: 8.h),
              FilledButton(
                onPressed: (_reason == null || _sending) ? null : _send,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.primaryForeground,
                  minimumSize: Size.fromHeight(48.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16.r),
                  ),
                ),
                child: Text(_sending ? 'Sending…' : 'Send report'),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
