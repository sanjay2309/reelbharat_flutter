import 'package:flutter_video_caching/flutter_video_caching.dart';
import 'package:video_player/video_player.dart';

import 'video_url_utils.dart';

/// Some CDNs / servers reject generic clients; ExoPlayer in release benefits from a normal UA.
const Map<String, String> kReelVideoHttpHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36 ReelBharat/1.0',
  'Accept': 'video/*,*/*',
};

final VideoPlayerOptions _kReelVideoPlayerOptions = VideoPlayerOptions(
  mixWithOthers: true,
);

/// Prefer textureView for stability; platformView can cause intermittent green/pixel artifacts
/// on some Android devices when scaled/overlaid.
VideoViewType _reelVideoViewType() {
  return VideoViewType.textureView;
}

/// Opens playback from the **API video URL** through [flutter_video_caching] local proxy
/// (segment cache) plus [video_player]. Thumbnail stays on [thumbUrl] in the UI.
Future<VideoPlayerController?> reelVideoController(String rawUrl) async {
  final url = normalizeVideoUrl(rawUrl);
  if (url.isEmpty) return null;
  if (!url.startsWith('http')) return null;

  return VideoPlayerController.networkUrl(
    url.toLocalUri(),
    httpHeaders: kReelVideoHttpHeaders,
    videoPlayerOptions: _kReelVideoPlayerOptions,
    viewType: _reelVideoViewType(),
  );
}

/// Direct network playback (no proxy cache).
///
/// Useful as a fallback on devices where local proxy / cache integration fails.
Future<VideoPlayerController?> reelVideoControllerDirect(String rawUrl) async {
  final url = normalizeVideoUrl(rawUrl);
  if (url.isEmpty) return null;
  if (!url.startsWith('http')) return null;

  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  return VideoPlayerController.networkUrl(
    uri,
    httpHeaders: kReelVideoHttpHeaders,
    videoPlayerOptions: _kReelVideoPlayerOptions,
    viewType: _reelVideoViewType(),
  );
}

/// Optional warm-up for the cache layer (same headers as playback when possible).
void prefetchReelVideoCache(String rawUrl) {
  final url = normalizeVideoUrl(rawUrl);
  if (url.isEmpty || !url.startsWith('http')) return;
  VideoCaching.precache(
    url,
    headers: Map<String, Object>.from(kReelVideoHttpHeaders),
  );
}
