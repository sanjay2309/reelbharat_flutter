import 'dart:convert';

import 'package:socket_io_client/socket_io_client.dart' as socket_io;

import '../core/api/api_client.dart';
import '../core/api/api_constants.dart';
import '../models/chat_model.dart';

/// Realtime chat over Socket.IO. Client emits: `send_message`, `typing`,
/// `stop_typing`, `mark_read`. Incoming event names depend on the server
/// (we listen to several common aliases).
class ChatSocketService {
  ChatSocketService._(this._socket, this.conversationId, this.currentUserId);

  final socket_io.Socket _socket;
  final int conversationId;
  final int currentUserId;

  bool get isConnected => _socket.connected;

  static Map<String, dynamic>? _asJsonMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String) {
      try {
        final d = jsonDecode(data);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (_) {}
    }
    return null;
  }

  /// Same spirit as chat JSON ints: int, double, "25", "25.0".
  static int _parseChatInt(Object? v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    final s = v.toString().trim();
    final i = int.tryParse(s);
    if (i != null) return i;
    final d = double.tryParse(s);
    if (d != null) return d.round();
    return 0;
  }

  static int? _typingUserId(dynamic data) {
    if (data is int) return data > 0 ? data : null;
    if (data is num) {
      final n = data.toInt();
      return n > 0 ? n : null;
    }
    Map<String, dynamic>? m = _asJsonMap(data);
    if (m == null) return null;

    int pick(Map<String, dynamic> map) {
      final v = map['user_id'] ??
          map['sender_id'] ??
          map['userId'] ??
          map['senderId'] ??
          map['from_user_id'] ??
          map['typing_user_id'];
      final id = _parseChatInt(v);
      return id > 0 ? id : 0;
    }

    var id = pick(m);
    if (id <= 0) {
      final inner = _asJsonMap(m['data']);
      if (inner != null) id = pick(inner);
    }
    return id > 0 ? id : null;
  }

  static bool _sameChatUser(int a, int b) {
    if (a <= 0 || b <= 0) return false;
    return a == b;
  }

  static ChatMessage? parseIncomingMessage(
    dynamic data,
    int expectConversationId,
  ) {
    ChatMessage? tryRow(Map<String, dynamic>? m) {
      if (m == null) return null;
      try {
        final msg = ChatMessage.fromJson(m);
        if (msg.message.isEmpty && msg.id <= 0) return null;
        if (expectConversationId > 0 &&
            msg.conversationId > 0 &&
            msg.conversationId != expectConversationId) {
          return null;
        }
        return msg;
      } catch (_) {
        return null;
      }
    }

    final top = _asJsonMap(data);
    if (top == null) return null;
    return tryRow(top) ??
        tryRow(_asJsonMap(top['data'])) ??
        tryRow(_asJsonMap(top['message'])) ??
        tryRow(_asJsonMap(top['chat_message']));
  }

  static ChatSocketService? connect({
    required int conversationId,
    required int currentUserId,
    required void Function(ChatMessage message) onMessage,
    void Function(int readBy, int count)? onMessagesRead,
    void Function(bool isTyping)? onPeerTyping,
    void Function()? onConnected,
    void Function(Object? error)? onError,
  }) {
    final raw = ApiClient.authToken?.trim();
    if (raw == null || raw.isEmpty) return null;
    final token =
        raw.toLowerCase().startsWith('bearer ') ? raw.substring(7).trim() : raw;

    final builder = socket_io.OptionBuilder()
        .enableForceNew()
        .setTransports(['websocket', 'polling'])
        // As per backend doc: auth { token: USER_JWT_TOKEN }
        .setAuth(<String, dynamic>{'token': token});
    final path = ApiConstants.socketIoPath.trim();
    if (path.isNotEmpty) {
      builder.setPath(path);
    }

    final socket =
        socket_io.io(ApiConstants.socketConnectUrl, builder.build());
    final svc = ChatSocketService._(socket, conversationId, currentUserId);
    svc._bind(
      onMessage: onMessage,
      onMessagesRead: onMessagesRead,
      onPeerTyping: onPeerTyping,
      onConnected: onConnected,
      onError: onError,
    );
    return svc;
  }

  void _bind({
    required void Function(ChatMessage message) onMessage,
    void Function(int readBy, int count)? onMessagesRead,
    void Function(bool isTyping)? onPeerTyping,
    void Function()? onConnected,
    void Function(Object? error)? onError,
  }) {
    void handleRawMessage(dynamic data) {
      final msg = parseIncomingMessage(data, conversationId);
      if (msg != null) onMessage(msg);
    }

    _socket.on('connect', (_) {
      emitMarkRead(); // safe fire-and-forget
      onConnected?.call();
    });
    _socket.on('connect_error', (d) => onError?.call(d));
    _socket.on('error', (d) => onError?.call(d));

    const incomingNames = <String>[
      'receive_message',
      // also listen to notification stream if service is used globally
      'new_message_notification',
    ];
    for (final name in incomingNames) {
      _socket.on(name, handleRawMessage);
    }

    if (onPeerTyping != null) {
      _socket.on('user_typing', (data) {
        final uid = _typingUserId(data);
        // Ignore self (same account typing); require a known other user id.
        if (uid != null && !_sameChatUser(uid, currentUserId)) {
          onPeerTyping(true);
        }
      });
      _socket.on('user_stop_typing', (data) {
        final uid = _typingUserId(data);
        // Clear when peer stopped, or broadcast (no uid) — never clear only for self-echo.
        if (uid == null || !_sameChatUser(uid, currentUserId)) {
          onPeerTyping(false);
        }
      });
    }

    if (onMessagesRead != null) {
      _socket.on('messages_read', (data) {
        final m = _asJsonMap(data);
        if (m == null) return;
        final cid =
            int.tryParse((m['conversation_id'] ?? '').toString()) ?? 0;
        if (cid > 0 && cid != conversationId) return;
        final readBy =
            int.tryParse((m['read_by'] ?? m['user_id'] ?? '').toString()) ?? 0;
        final count = int.tryParse((m['count'] ?? m['read_count'] ?? '')
                .toString()) ??
            0;
        if (readBy > 0) onMessagesRead(readBy, count);
      });
    }
  }

  /// Emits `send_message` and returns the server-acked message (if available).
  Future<ChatMessage?> emitSendMessageAck({
    required String message,
    int? receiverId,
    int? reelId,
  }) {
    final payload = <String, dynamic>{
      'conversation_id': conversationId,
      'message': message,
    };
    if (receiverId != null && receiverId > 0) {
      payload['receiver_id'] = receiverId;
    }
    if (reelId != null && reelId > 0) {
      payload['reel_id'] = reelId;
    }
    // The server acks { status: true, data: message } or { status: false,
    // message: "<error text>" }. Only a successful ack is a message; a failure
    // must not be parsed into a chat bubble.
    //
    // Without a timeout a lost ack is never answered, and the message looks
    // sent forever. That happens after iOS resumes the app: the socket still
    // counts as connected until its ping times out, up to ~85 s.
    return _socket
        .timeout(15000)
        .emitWithAckAsync('send_message', payload)
        .then((resp) {
          final top = _asJsonMap(resp);
          if (top == null || top['status'] != true) return null;
          return parseIncomingMessage(top['data'] ?? top, conversationId);
        })
        .catchError((_) => null);
  }

  void emitTyping() {
    _socket.emit('typing', {'conversation_id': conversationId});
  }

  void emitStopTyping() {
    _socket.emit('stop_typing', {'conversation_id': conversationId});
  }

  void emitMarkRead() {
    _socket.emit('mark_read', {'conversation_id': conversationId});
  }

  Future<int> emitMarkReadAck() async {
    try {
      final resp = await _socket.emitWithAckAsync(
        'mark_read',
        {'conversation_id': conversationId},
      );
      final m = _asJsonMap(resp);
      if (m == null) return 0;
      return int.tryParse((m['read_count'] ?? m['count'] ?? 0).toString()) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  void emitJoinConversation() {
    _socket.emit('join_conversation', {'conversation_id': conversationId});
  }

  void dispose() {
    _socket.dispose();
  }
}
