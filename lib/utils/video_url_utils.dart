import '../core/api/api_constants.dart';

/// Normalizes backend video URLs:
/// - If API returns concatenated URL (e.g. base + "https://..."), keep the direct URL.
/// - If API returns a relative uploads path, prefix with [ApiConstants.uploadsBaseUrl].
/// - Replace spaces with `%20` for stable playback on Android.
String normalizeVideoUrl(String? url) {
  if (url == null || url.trim().isEmpty) return '';
  final raw = url.trim();

  // Some APIs concatenate baseUrl + httpsUrl; prefer the direct https/http segment.
  final httpsIdx = raw.indexOf('https://', 1);
  if (httpsIdx > 0) {
    return raw.substring(httpsIdx).trim().replaceAll(' ', '%20');
  }
  final httpIdx = raw.indexOf('http://', 1);
  if (httpIdx > 0) {
    return raw.substring(httpIdx).trim().replaceAll(' ', '%20');
  }

  // Relative path → uploads base.
  if (!raw.startsWith('http')) {
    return ApiConstants.profilePhotoUrl(raw).replaceAll(' ', '%20');
  }

  return raw.replaceAll(' ', '%20');
}
