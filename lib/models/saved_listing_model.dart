/// Item from get-saved-listing API (saved reel for user).
class SavedListingModel {
  const SavedListingModel({
    required this.id,
    required this.userId,
    required this.reelId,
    required this.reelTitle,
    required this.videoUrl,
    this.reelThumb,
    this.createdDate,
    this.totalView,
  });

  final String id;
  final String userId;
  final String reelId;
  final String reelTitle;
  final String videoUrl;
  final String? reelThumb;
  final String? createdDate;
  final String? totalView;

  factory SavedListingModel.fromJson(Map<String, dynamic> json) {
    String? str(dynamic v) {
      final s = v?.toString();
      return (s != null && s.isNotEmpty) ? s : null;
    }

    Map<String, dynamic>? asMap(dynamic v) {
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
      return null;
    }

    final reel = asMap(json['reel']);
    final reelTitle =
        (json['reel_title'] ?? reel?['reel_title'] ?? reel?['title'] ?? '')
            .toString();
    final videoUrl = (json['video_url'] ?? reel?['video_url'] ?? '').toString();
    final thumb =
        str(json['reel_thumb']) ??
        str(reel?['reel_thumb']) ??
        str(reel?['thumb']) ??
        str(reel?['image']);
    return SavedListingModel(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      reelId: (json['reel_id'] ?? '').toString(),
      reelTitle: reelTitle,
      videoUrl: videoUrl,
      reelThumb: thumb,
      createdDate: str(json['created_date']),
      totalView:
          str(json['total_view']) ??
          str(json['view_count']) ??
          str(json['viewCount']) ??
          str(json['views']) ??
          str(json['totalViews']) ??
          str(reel?['total_view']) ??
          str(reel?['view_count']) ??
          str(reel?['viewCount']) ??
          str(reel?['totalViews']) ??
          str(reel?['views']),
    );
  }
}
