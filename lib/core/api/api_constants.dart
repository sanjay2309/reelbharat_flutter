/// API base URL — auth JWT [ApiClient.setAuthToken] thi set thay, static key nathi.
/// Static base: `https://api.reelbharat.com/api/v1` + dynamic paths (e.g. `/auth/login`, `/reel/get-reels`).
class ApiConstants {
  ApiConstants._();

  static const String baseUrl = 'https://reel2.reelbharat.com/api/v1';

  /// Socket server URL if different from API host (ex: `http://your-server:3001`).
  /// Leave empty to use [socketOrigin].
  static const String socketServerUrlOverride = '';

  /// Socket.IO server host (same scheme/host/port as [baseUrl], without `/api/v1`).
  static String get socketOrigin {
    final o = socketServerUrlOverride.trim();
    if (o.isNotEmpty) return o;
    return Uri.parse(baseUrl).origin;
  }

  /// Namespace segment for `io()`, e.g. `/chat`. Empty = default `/`.
  static const String socketNamespace = '';

  /// Engine path if not default `/socket.io/`. Empty = client default.
  static const String socketIoPath = '';

  /// Full URL passed to `IO.io()` (origin + optional namespace).
  static String get socketConnectUrl {
    final origin = socketOrigin.replaceAll(RegExp(r'/+$'), '');
    final ns = socketNamespace.trim();
    if (ns.isEmpty) return '$origin/';
    final path = ns.startsWith('/') ? ns : '/$ns';
    return '$origin$path';
  }

  /// Profile/upload images base (relative path mate full URL) — adjust if backend uses another host/path.
  static const String uploadsBaseUrl = 'https://reel2.reelbharat.com/public';

  static String profilePhotoUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    final base = uploadsBaseUrl.endsWith('/') ? uploadsBaseUrl : '$uploadsBaseUrl/';
    final p = path.startsWith('/') ? path.substring(1) : path;
    return '$base$p';
  }
}
