import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../utils/video_url_utils.dart';

/// Downloads remote reel video, transcodes to **max 1280×720** H.264 (CRF 20) for clear
/// playback, caches under app cache. Used when the backend does not serve a separate 720 URL.
///
/// On failure returns `null` so callers can fall back to direct network streaming.
class VideoLocalPlaybackCache {
  VideoLocalPlaybackCache._();

  static final VideoLocalPlaybackCache _instance = VideoLocalPlaybackCache._();
  static final Map<String, Future<String?>> _inFlight = {};

  /// Max download size before aborting (safety).
  static const int _maxDownloadBytes = 200 * 1024 * 1024;

  /// Returns a cached 720p file path only if it already exists (never blocks on download).
  static Future<String?> cachedFilePathIfReady(String rawUrl) async {
    if (kIsWeb) return null;
    final url = normalizeVideoUrl(rawUrl);
    if (url.isEmpty) return null;
    return _instance._existingCachePath(url);
  }

  static Future<String?> prepareLocalPlaybackPath(String rawUrl) {
    if (kIsWeb) return Future.value(null);
    final url = normalizeVideoUrl(rawUrl);
    if (url.isEmpty) return Future.value(null);
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return Future.value(null);
    }
    return _instance._getOrCreate(url);
  }

  Future<String?> _existingCachePath(String url) async {
    final key = md5.convert(utf8.encode(url)).toString();
    final dir = await _cacheDir();
    final outFile = File('${dir.path}/$key.mp4');
    if (await outFile.exists() && await outFile.length() > 1024) {
      return outFile.absolute.path;
    }
    return null;
  }

  Future<String?> _getOrCreate(String url) async {
    final key = md5.convert(utf8.encode(url)).toString();
    final dir = await _cacheDir();
    final outFile = File('${dir.path}/$key.mp4');
    final existing = await _existingCachePath(url);
    if (existing != null) return existing;

    return _inFlight.putIfAbsent(
      key,
      () => _downloadAndTranscode(url, key, dir, outFile).whenComplete(() {
        _inFlight.remove(key);
      }),
    );
  }

  Future<Directory> _cacheDir() async {
    final base = await getApplicationCacheDirectory();
    final d = Directory('${base.path}/reel_playback_720');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<String?> _downloadAndTranscode(
    String url,
    String key,
    Directory dir,
    File outFile,
  ) async {
    final dlPath = '${dir.path}/$key.src_dl';
    final dl = File(dlPath);
    try {
      if (await dl.exists()) await dl.delete();
      final uri = Uri.parse(url);
      final client = http.Client();
      try {
        final req = http.Request('GET', uri);
        req.headers['User-Agent'] = 'ReelBharat/1.0';
        final streamed = await client.send(req);
        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          return null;
        }
        var received = 0;
        final sink = dl.openWrite();
        try {
          await for (final chunk in streamed.stream) {
            received += chunk.length;
            if (received > _maxDownloadBytes) {
              throw Exception('Video too large');
            }
            sink.add(chunk);
          }
        } finally {
          await sink.close();
        }
      } finally {
        client.close();
      }

      if (!await dl.exists() || await dl.length() < 512) return null;

      if (await outFile.exists()) await outFile.delete();

      final args = <String>[
        '-y',
        '-i',
        dl.absolute.path,
        '-vf',
        'scale=w=1280:h=720:force_original_aspect_ratio=decrease,format=yuv420p',
        '-c:v',
        'libx264',
        '-preset',
        'fast',
        '-crf',
        '20',
        '-c:a',
        'aac',
        '-b:a',
        '160k',
        '-movflags',
        '+faststart',
        '-threads',
        '0',
        outFile.absolute.path,
      ];

      final session = await FFmpegKit.executeWithArguments(args);
      final code = await session.getReturnCode();
      if (!ReturnCode.isSuccess(code)) {
        if (await outFile.exists()) await outFile.delete();
        return null;
      }
      if (!await outFile.exists() || await outFile.length() < 512) {
        return null;
      }
      return outFile.absolute.path;
    } catch (_) {
      if (await outFile.exists()) {
        try {
          await outFile.delete();
        } catch (_) {}
      }
      return null;
    } finally {
      if (await dl.exists()) {
        try {
          await dl.delete();
        } catch (_) {}
      }
    }
  }
}
