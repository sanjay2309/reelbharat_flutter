/// Model for a hook video returned by the server.
class HookVideoModel {
  const HookVideoModel({
    required this.id,
    required this.videoUrl,
    this.thumbnailUrl,
    this.durationSec,
  });

  final String id;
  final String videoUrl;
  final String? thumbnailUrl;
  final int? durationSec;

  factory HookVideoModel.fromJson(Map<String, dynamic> json) {
    String s(Object? v) => (v ?? '').toString().trim();
    return HookVideoModel(
      id: s(json['id']),
      videoUrl: s(json['video_url']),
      thumbnailUrl: s(json['thumbnail_url']).isEmpty ? null : s(json['thumbnail_url']),
      durationSec: json['duration'] is num ? (json['duration'] as num).toInt() : null,
    );
  }
}
