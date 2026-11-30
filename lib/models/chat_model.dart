/// True when a message body is only a link to an image we can render.
///
/// Image attachments are stored as their URL in the message text: the
/// `messages` table has no attachment column, so the URL itself is the marker.
/// Used by the chat bubbles and by the inbox preview.
bool isImageMessageText(String raw) {
  final t = raw.trim();
  if (!t.startsWith('http://') && !t.startsWith('https://')) return false;
  if (t.contains(' ')) return false;
  final path = Uri.tryParse(t)?.path.toLowerCase() ?? '';
  return path.endsWith('.jpg') ||
      path.endsWith('.jpeg') ||
      path.endsWith('.png') ||
      path.endsWith('.webp') ||
      path.endsWith('.gif');
}

int _chatJsonInt(Object? v) {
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

class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.reelId,
    required this.senderId,
    required this.receiverId,
  });

  final int id;
  final int reelId;
  final int senderId;
  final int receiverId;

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    return ChatConversation(
      id: _chatJsonInt(json['id']),
      reelId: _chatJsonInt(json['reel_id']),
      senderId: _chatJsonInt(json['sender_id']),
      receiverId: _chatJsonInt(json['receiver_id']),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.message,
    required this.isRead,
    required this.createdDate,
  });

  final int id;
  final int conversationId;
  final int senderId;
  final String message;
  final bool isRead;
  final String createdDate;

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final readRaw = (json['is_read'] ?? json['isRead'] ?? '').toString();
    final isRead = readRaw == '1' || readRaw.toLowerCase() == 'true';
    final text = (json['message'] ??
            json['content'] ??
            json['text'] ??
            json['body'] ??
            '')
        .toString();
    return ChatMessage(
      id: _chatJsonInt(json['id']),
      conversationId:
          _chatJsonInt(json['conversation_id'] ?? json['conversationId']),
      senderId: _chatJsonInt(
        json['sender_id'] ?? json['senderId'] ?? json['from_user_id'],
      ),
      message: text,
      isRead: isRead,
      createdDate:
          (json['created_date'] ?? json['created_at'] ?? json['createdDate'] ?? '')
              .toString(),
    );
  }
}

class ChatPagination {
  const ChatPagination({
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
    required this.hasMore,
  });

  final int page;
  final int limit;
  final int total;
  final int totalPages;
  final bool hasMore;

  factory ChatPagination.fromJson(Map<String, dynamic> json) {
    int asInt(Object? v) => int.tryParse((v ?? '').toString()) ?? 0;
    bool asBool(Object? v) {
      if (v == true) return true;
      if (v == 1 || v == '1') return true;
      if (v is String && v.toLowerCase() == 'true') return true;
      return false;
    }

    return ChatPagination(
      page: _chatJsonInt(json['page']),
      limit: _chatJsonInt(json['limit']),
      total: _chatJsonInt(json['total']),
      totalPages: _chatJsonInt(json['total_pages'] ?? json['totalPages']),
      hasMore: asBool(json['has_more'] ?? json['hasMore']),
    );
  }
}

