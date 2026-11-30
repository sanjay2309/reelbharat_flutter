import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:get/get.dart';

import 'api_constants.dart';
import '../../screens/login_screen.dart';
import '../../screens/otp_verification_screen.dart';
import '../../utils/create_reel_log.dart';

/// Single HTTP client — [Authorization] is the JWT from login `data.token` (Bearer), not a static key.
class ApiClient {
  ApiClient._();

  static final ApiClient _instance = ApiClient._();
  static ApiClient get instance => _instance;

  static String? _authToken;

  /// Call from [AuthProvider] on login / restore / logout.
  static void setAuthToken(String? token) {
    final t = token?.trim();
    _authToken = (t != null && t.isNotEmpty) ? t : null;
  }

  static String? get authToken => _authToken;

  static String get _baseUrl => ApiConstants.baseUrl;

  static String? _authorizationValue() {
    final t = _authToken;
    if (t == null || t.isEmpty) return null;
    if (t.toLowerCase().startsWith('bearer ')) return t;
    return 'Bearer $t';
  }

  static Map<String, String> _headers({bool jsonBody = false}) {
    final h = <String, String>{
      'Accept': 'application/json',
    };
    if (jsonBody) {
      h['Content-Type'] = 'application/json';
    }
    final auth = _authorizationValue();
    if (auth != null) {
      h['Authorization'] = auth;
    }
    return h;
  }

  static const Duration _timeout = Duration(seconds: 600);

  static bool _handlingUnauthorized = false;

  static Future<void> _handleUnauthorized() async {
    // No token means there was never a session to expire. A 401 here is just
    // "you are not signed in" — usually a provider polling an authenticated
    // endpoint while logged out. Treating it as an expiry wiped user_json and
    // fired Get.offAll(LoginScreen), which is what yanked the user off the OTP
    // screen mid-verification and destroyed the route that restores it.
    if (_authToken == null) return;
    if (_handlingUnauthorized) return;
    // Never tear down an in-flight phone verification.
    if (OTPVerificationScreen.isOnScreen) return;
    _handlingUnauthorized = true;
    try {
      setAuthToken(null);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('user_json');
      } catch (_) {}

      final r = (Get.currentRoute).toLowerCase();
      if (!r.contains('login')) {
        Get.offAll(() => const LoginScreen());
      }
    } finally {
      // Keep it "true" for this session to avoid repeated redirects.
    }
  }

  /// Endpoints that are reached while logged out. A 401 from these means
  /// "those credentials/OTP were wrong" — it does NOT mean the session expired,
  /// so the global sign-out redirect must not fire. Without this, a 401 from
  /// the forgot-password endpoints tore down the OTP screen with
  /// Get.offAll(LoginScreen) before the code could be entered.
  static const List<String> _publicAuthPaths = <String>[
    '/auth/login',
    '/auth/register',
    '/auth/send-otp-forgotpwd',
    '/auth/verify-otp-forgotpwd',
    '/auth/reset-password',
  ];

  static bool _isPublicAuthPath(String path) {
    final p = path.toLowerCase();
    return _publicAuthPaths.any((e) => p.startsWith(e));
  }

  static Future<http.Response> _guard401(
    String path,
    Future<http.Response> future,
  ) async {
    final res = await future;
    if (res.statusCode == 401 && !_isPublicAuthPath(path)) {
      await _handleUnauthorized();
    }
    return res;
  }

  /// GET request
  static Future<http.Response> get(String path, {Map<String, String>? queryParams}) async {
    final uri = queryParams != null && queryParams.isNotEmpty
        ? Uri.parse('$_baseUrl$path').replace(queryParameters: queryParams)
        : Uri.parse('$_baseUrl$path');
    return _guard401(path, http.get(uri, headers: _headers(jsonBody: false)).timeout(_timeout));
  }

  /// Best-effort content type from a file extension.
  static MediaType? _mediaTypeForPath(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0) return null;
    switch (path.substring(dot + 1).toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return MediaType('image', 'jpeg');
      case 'png':
        return MediaType('image', 'png');
      case 'webp':
        return MediaType('image', 'webp');
      case 'gif':
        return MediaType('image', 'gif');
      case 'mp4':
        return MediaType('video', 'mp4');
      case 'mov':
        return MediaType('video', 'quicktime');
      case 'm4a':
        return MediaType('audio', 'mp4');
      case 'mp3':
        return MediaType('audio', 'mpeg');
      default:
        return null;
    }
  }

  /// POST request — body as JSON map. [timeout] overrides the long default
  /// (sized for uploads) for calls a user is actively waiting on.
  static Future<http.Response> post(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    return _guard401(path, http
        .post(
          uri,
          headers: _headers(jsonBody: true),
          body: jsonEncode(body),
        )
        .timeout(timeout ?? _timeout));
  }

  /// POST form-urlencoded (e.g. login/register with form fields)
  static Future<http.Response> postForm(String path, Map<String, String> body) async {
    final uri = Uri.parse('$_baseUrl$path');
    return _guard401(path, http
        .post(
          uri,
          headers: _headers(jsonBody: false),
          body: body,
        )
        .timeout(_timeout));
  }

  /// POST multipart/form-data (e.g. update-profile with profile_photo file)
  static Future<http.Response> postMultipart(
    String path,
    Map<String, String> fields, {
    String? fileKey,
    File? file,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final request = http.MultipartRequest('POST', uri);
    final h = _headers(jsonBody: false);
    for (final e in h.entries) {
      request.headers[e.key] = e.value;
    }
    for (final e in fields.entries) {
      request.fields[e.key] = e.value;
    }
    if (fileKey != null && file != null && await file.exists()) {
      request.files.add(
        await http.MultipartFile.fromPath(
          fileKey,
          file.path,
          // Without this every part is sent as application/octet-stream, which
          // servers reject when they validate the type (and which ends up as
          // the stored S3 content type).
          contentType: _mediaTypeForPath(file.path),
        ),
      );
    }
    if (kDebugMode && path.contains('create-reel-manual')) {
      int? fileBytes;
      if (file != null) {
        try {
          fileBytes = await file.length();
        } catch (_) {}
      }
      createReelLogHttpMultipartRequest(
        path: path,
        fields: Map<String, String>.from(request.fields),
        fileKey: fileKey,
        file: file,
        fileBytes: fileBytes,
      );
    }
    final streamed = await request.send().timeout(_timeout);
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode == 401) {
      await _handleUnauthorized();
    }
    return res;
  }
}
