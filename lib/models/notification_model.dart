/// Item from get-notification API.
class NotificationModel {
  const NotificationModel({
    required this.id,
    required this.isRead,
    required this.message,
    required this.createdDate,
    required this.userId,
    this.senderId,
    this.type,
    this.title,
    this.reelId,
    this.conversationId,
    this.fullName,
    this.profilePhoto,
    this.reelTitle,
    this.reelThumb,
  });

  final String id;
  final bool isRead;
  final String message;
  final String createdDate;
  final String userId;
  final String? senderId;
  final String? type;
  final String? title;
  final String? reelId;
  final String? conversationId;
  final String? fullName;
  final String? profilePhoto;
  final String? reelTitle;
  final String? reelThumb;

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    String str(dynamic v) => (v ?? '').toString();
    String? strOpt(dynamic v) {
      final s = v?.toString();
      return (s != null && s.isNotEmpty) ? s : null;
    }
    bool boolish(dynamic v) {
      if (v == true) return true;
      final s = (v ?? '').toString().trim().toLowerCase();
      return s == '1' || s == 'true' || s == 'yes';
    }
    final sender = json['sender'] is Map ? Map<String, dynamic>.from(json['sender']) : null;
    final reel = json['reel'] is Map ? Map<String, dynamic>.from(json['reel']) : null;
    return NotificationModel(
      id: str(json['id']),
      isRead: boolish(json['is_read'] ?? json['isRead'] ?? json['read']),
      message: str(
        json['nofication_msg'] ??
            json['notification_msg'] ??
            json['message'] ??
            json['nofication_message'],
      ),
      createdDate: str(json['created_date']),
      userId: str(json['user_id']),
      senderId: strOpt(json['sender_id']),
      type: strOpt(json['type']),
      title: strOpt(json['title']),
      reelId: strOpt(json['reel_id']),
      conversationId: strOpt(json['conversation_id']),
      fullName: strOpt(json['full_name'] ?? sender?['full_name']),
      profilePhoto: strOpt(json['profile_photo'] ?? sender?['profile_photo']),
      reelTitle: strOpt(reel?['reel_title'] ?? json['reel_title']),
      reelThumb: strOpt(reel?['reel_thumb'] ?? json['reel_thumb']),
    );
  }
}
