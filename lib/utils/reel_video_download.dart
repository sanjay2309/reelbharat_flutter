import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

Future<void> _putTempInDownloadsAndGallery(File tempFile, String safeId, int ts) async {
  if (Platform.isAndroid) {
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) {
        final dest = File('${downloads.path}/ReelBharat_${safeId}_$ts.mp4');
        await tempFile.copy(dest.path);
      }
    } catch (e, st) {
      debugPrint('[ReelVideoDownload] Public Downloads copy skipped: $e $st');
    }
  }

  final granted = await Gal.requestAccess();
  if (!granted) {
    try {
      await tempFile.delete();
    } catch (_) {}
    throw Exception('Storage access was denied. Allow access to save videos.');
  }

  try {
    await Gal.putVideo(tempFile.path);
  } finally {
    try {
      await tempFile.delete();
    } catch (_) {}
  }
}

/// Downloads the reel [videoUrl] to a temp file, copies to the public **Downloads**
/// folder on Android when the OS allows it, then saves to the device gallery via
/// [Gal.putVideo] so the clip appears in Photos / gallery apps.
Future<void> downloadReelVideoToDevice({
  required String videoUrl,
  required String reelId,
}) async {
  if (kIsWeb) {
    throw UnsupportedError('Video download is not supported on web.');
  }
  final trimmed = videoUrl.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError('Video URL is empty.');
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    throw ArgumentError('Video URL must be http(s).');
  }

  final tmpDir = await getTemporaryDirectory();
  final safeId = reelId.replaceAll(RegExp(r'[^\w\-]'), '_');
  final ts = DateTime.now().millisecondsSinceEpoch;
  final tempFile = File('${tmpDir.path}/reel_${safeId}_$ts.mp4');

  final client = http.Client();
  try {
    final streamed = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(minutes: 8));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException('HTTP ${streamed.statusCode}', uri: uri);
    }
    final sink = tempFile.openWrite();
    try {
      await streamed.stream.pipe(sink);
    } finally {
      await sink.close();
    }
  } finally {
    client.close();
  }

  await _putTempInDownloadsAndGallery(tempFile, safeId, ts);
}

/// Copies a local video file to a temp path, then uses the same **Downloads** + [Gal]
/// flow as [downloadReelVideoToDevice]. The original [absoluteFilePath] is not removed.
Future<void> saveLocalReelVideoToDevice({
  required String absoluteFilePath,
  required String reelId,
}) async {
  if (kIsWeb) {
    throw UnsupportedError('Video download is not supported on web.');
  }
  final src = File(absoluteFilePath);
  if (!await src.exists()) {
    throw ArgumentError('Video file not found.');
  }

  final tmpDir = await getTemporaryDirectory();
  final safeId = reelId.replaceAll(RegExp(r'[^\w\-]'), '_');
  final ts = DateTime.now().millisecondsSinceEpoch;
  final tempFile = File('${tmpDir.path}/reel_${safeId}_$ts.mp4');
  await src.copy(tempFile.path);

  await _putTempInDownloadsAndGallery(tempFile, safeId, ts);
}

/// Downloads a reel video to a temp `.mp4` for re-upload (repost). Does not save to gallery.
Future<File> downloadReelVideoToTempFile({
  required String videoUrl,
  required String reelId,
}) async {
  if (kIsWeb) {
    throw UnsupportedError('Video download is not supported on web.');
  }
  final trimmed = videoUrl.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError('Video URL is empty.');
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    throw ArgumentError('Video URL must be http(s).');
  }

  final tmpDir = await getTemporaryDirectory();
  final safeId = reelId.replaceAll(RegExp(r'[^\w\-]'), '_');
  final ts = DateTime.now().millisecondsSinceEpoch;
  final tempFile = File('${tmpDir.path}/repost_${safeId}_$ts.mp4');

  final client = http.Client();
  try {
    final streamed = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(minutes: 8));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException('HTTP ${streamed.statusCode}', uri: uri);
    }
    final sink = tempFile.openWrite();
    try {
      await streamed.stream.pipe(sink);
    } finally {
      await sink.close();
    }
  } finally {
    client.close();
  }

  return tempFile;
}
