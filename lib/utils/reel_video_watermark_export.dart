import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../services/video_audio_merge_service.dart';
import 'reel_video_download.dart';

/// Watermark image from app assets (`pubspec.yaml` → `assets/images/`).
///
/// Must be a transparent PNG of the mark alone: it is scaled to 15% of the
/// frame width and alpha-blended into the corner, so any baked-in background
/// or wordmark shows up as a box on the video.
const String kReelExportWatermarkAsset = 'assets/images/logo_mark.png';

/// Same technique as address/contact overlay: Flutter decodes PNG → raw RGBA,
/// FFmpeg [overlay] at **bottom-right**. Copies input to a temp path first so the
/// preview player is less likely to hold the same file open during encode.
Future<String> composeVideoWithCornerWatermark({
  required String inputVideoPath,
  required void Function(double progress) onProgress,
}) async {
  if (kIsWeb) {
    throw UnsupportedError('Video export is not supported on web.');
  }
  final input = File(inputVideoPath);
  if (!await input.exists()) {
    throw ArgumentError('Video file not found.');
  }

  final wmBytes =
      (await rootBundle.load(kReelExportWatermarkAsset)).buffer.asUint8List();
  if (wmBytes.isEmpty) {
    throw StateError('Watermark asset is empty: $kReelExportWatermarkAsset');
  }

  final tmpDir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final stagedInput = File('${tmpDir.path}/wm_staged_in_$stamp.mp4');

  await input.copy(stagedInput.path);
  onProgress(0.02);

  try {
    return await VideoAudioMergeService.applyBottomRightPngLogoOverlay(
      inputPath: stagedInput.absolute.path,
      logoPngBytes: wmBytes,
      margin: 24.0,
      widthPercent: 0.15,
      opacity: 0.8,
      onProgress: onProgress,
    );
  } finally {
    try {
      await stagedInput.delete();
    } catch (_) {}
  }
}

/// Title strip (top) + logo watermark (bottom-right) for gallery export.
Future<String> composeVideoWithTitleAndCornerWatermark({
  required String inputVideoPath,
  String? reelTitle,
  required void Function(double progress) onProgress,
}) async {
  if (kIsWeb) {
    throw UnsupportedError('Video export is not supported on web.');
  }
  final input = File(inputVideoPath);
  if (!await input.exists()) {
    throw ArgumentError('Video file not found.');
  }

  final wmBytes =
      (await rootBundle.load(kReelExportWatermarkAsset)).buffer.asUint8List();
  if (wmBytes.isEmpty) {
    throw StateError('Watermark asset is empty: $kReelExportWatermarkAsset');
  }

  final tmpDir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final stagedInput = File('${tmpDir.path}/wm_staged_in_$stamp.mp4');
  await input.copy(stagedInput.path);
  onProgress(0.02);

  var workPath = stagedInput.absolute.path;
  String? titlePath;
  final hasTitle = reelTitle != null && reelTitle.trim().isNotEmpty;

  try {
    if (hasTitle) {
      titlePath = await VideoAudioMergeService.applyTopReelTitleStripOverlay(
        inputPath: workPath,
        title: reelTitle!.trim(),
        onProgress: (p) => onProgress((0.02 + p * 0.38).clamp(0.02, 0.40)),
      );
      workPath = titlePath;
    }

    final wmBase = hasTitle ? 0.40 : 0.02;
    final wmSpan = hasTitle ? 0.58 : 0.98;
    return await VideoAudioMergeService.applyBottomRightPngLogoOverlay(
      inputPath: workPath,
      logoPngBytes: wmBytes,
      margin: 24.0,
      widthPercent: 0.15,
      opacity: 0.8,
      onProgress: (p) => onProgress((wmBase + p * wmSpan).clamp(0.0, 1.0)),
    );
  } finally {
    try {
      await stagedInput.delete();
    } catch (_) {}
    final tp = titlePath;
    if (tp != null) {
      try {
        await File(tp).delete();
      } catch (_) {}
    }
  }
}

/// Composes logo (FFmpeg overlay), then saves to gallery. Dialog: “Saving video” + %.
Future<void> exportWatermarkedVideoToGallery({
  required BuildContext context,
  required String inputVideoPath,
  required String reelId,
  String? reelTitle,
  bool skipWatermark = false,
}) async {
  if (kIsWeb) {
    throw UnsupportedError('Video export is not supported on web.');
  }
  if (!context.mounted) {
    throw StateError('Context is not mounted.');
  }

  final progress = ValueNotifier<double>(0.0);
  BuildContext? dialogContext;

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      dialogContext = ctx;
      return PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Saving video'),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, v, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: v >= 1.0 ? 1.0 : v.clamp(0.01, 0.99),
                  ),
                  SizedBox(height: 12),
                  Text(
                    v >= 1.0
                        ? '100%'
                        : (v < 0.01
                              ? 'Starting…'
                              : '${(v * 100).floor().clamp(1, 99)}%'),
                    textAlign: TextAlign.center,
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );

  String? composedPath;
  try {

    final hasTitle = reelTitle != null && reelTitle.trim().isNotEmpty;

    if (skipWatermark && !hasTitle) {
      // 90s plan, no title — save directly.
      progress.value = 0.5;
      await saveLocalReelVideoToDevice(
        absoluteFilePath: inputVideoPath,
        reelId: reelId,
      );
    } else if (skipWatermark && hasTitle) {
      // 90s plan — title strip only, no logo watermark.
      composedPath = await VideoAudioMergeService.applyTopReelTitleStripOverlay(
        inputPath: inputVideoPath,
        title: reelTitle!.trim(),
        onProgress: (p) => progress.value = p.clamp(0.0, 1.0),
      );
      await saveLocalReelVideoToDevice(
        absoluteFilePath: composedPath,
        reelId: reelId,
      );
    } else {
      composedPath = await composeVideoWithTitleAndCornerWatermark(
        inputVideoPath: inputVideoPath,
        reelTitle: reelTitle,
        onProgress: (p) {
          progress.value = p.clamp(0.0, 1.0);
        },
      );
      await saveLocalReelVideoToDevice(
        absoluteFilePath: composedPath,
        reelId: reelId,
      );
    }
    progress.value = 1.0;
  } finally {
    final d = dialogContext;
    if (d != null && d.mounted) {
      Navigator.of(d, rootNavigator: true).pop();
    }
    progress.dispose();
    final path = composedPath;
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }
}

/// Downloads a reel from [videoUrl], optional title strip + logo watermark via FFmpeg,
/// then saves to the device gallery.
///
/// Progress dialog phases:
///   • 0–40 %  → HTTP download
///   • 40–70 % → Title strip (when [reelTitle] is set)
///   • 70–100% → Logo watermark
Future<void> exportWatermarkedVideoFromUrlToGallery({
  required BuildContext context,
  required String videoUrl,
  required String reelId,
  String? reelTitle,
  bool skipWatermark = false,
}) async {
  if (kIsWeb) {
    throw UnsupportedError('Video export is not supported on web.');
  }
  if (!context.mounted) {
    throw StateError('Context is not mounted.');
  }

  final trimmedUrl = videoUrl.trim();
  if (trimmedUrl.isEmpty) throw ArgumentError('Video URL is empty.');
  final uri = Uri.tryParse(trimmedUrl);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    throw ArgumentError('Video URL must be http(s). Got: $trimmedUrl');
  }

  final progress = ValueNotifier<double>(0.0);
  BuildContext? dialogContext;

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      dialogContext = ctx;
      return PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Saving video'),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, v, child) {
              final lbl = v < 0.40
                  ? 'Downloading…'
                  : (v < 0.70 && (reelTitle?.trim().isNotEmpty ?? false)
                        ? 'Adding title…'
                        : 'Adding watermark…');
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    lbl,
                    style: const TextStyle(fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: v >= 1.0 ? 1.0 : v.clamp(0.01, 0.99),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    v >= 1.0
                        ? '100%'
                        : (v < 0.01
                              ? 'Starting…'
                              : '${(v * 100).floor().clamp(1, 99)}%'),
                    textAlign: TextAlign.center,
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );

  File? tempDownload;
  String? composedPath;
  try {
    // Phase 1: Download video from URL (progress 0.0 → 0.40)
    final tmpDir = await getTemporaryDirectory();
    final safeId = reelId.replaceAll(RegExp(r'[^\w\-]'), '_');
    final ts = DateTime.now().millisecondsSinceEpoch;
    tempDownload = File('${tmpDir.path}/wm_dl_${safeId}_$ts.mp4');

    final client = http.Client();
    try {
      final streamed = await client
          .send(http.Request('GET', uri))
          .timeout(const Duration(minutes: 10));
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw HttpException('HTTP ${streamed.statusCode}', uri: uri);
      }
      final total = streamed.contentLength ?? 0;
      var received = 0;
      final sink = tempDownload.openWrite();
      try {
        await for (final chunk in streamed.stream) {
          sink.add(chunk);
          received += chunk.length;
          progress.value = total > 0
              ? (received / total * 0.40).clamp(0.0, 0.40)
              : 0.1;
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }

    progress.value = 0.40;


    final hasTitle = reelTitle != null && reelTitle.trim().isNotEmpty;
    debugPrint('[WatermarkExport] skipWatermark=$skipWatermark reelTitle=$reelTitle hasTitle=$hasTitle');

    if (skipWatermark && !hasTitle) {
      // 90s plan, no title — save directly.
      progress.value = 0.80;
      await saveLocalReelVideoToDevice(
        absoluteFilePath: tempDownload.path,
        reelId: reelId,
      );
    } else if (skipWatermark && hasTitle) {
      // 90s plan — title strip only, no logo watermark.
      composedPath = await VideoAudioMergeService.applyTopReelTitleStripOverlay(
        inputPath: tempDownload.path,
        title: reelTitle!.trim(),
        onProgress: (p) => progress.value = (0.40 + p * 0.60).clamp(0.40, 1.0),
      );
      await saveLocalReelVideoToDevice(
        absoluteFilePath: composedPath,
        reelId: reelId,
      );
    } else {
      // Phase 2–3: Title strip (optional) + watermark via FFmpeg.
      composedPath = await composeVideoWithTitleAndCornerWatermark(
        inputVideoPath: tempDownload.path,
        reelTitle: reelTitle,
        onProgress: (p) {
          progress.value = (0.40 + p * 0.60).clamp(0.40, 1.0);
        },
      );
      await saveLocalReelVideoToDevice(
        absoluteFilePath: composedPath,
        reelId: reelId,
      );
    }

    progress.value = 1.0;
  } finally {
    final d = dialogContext;
    if (d != null && d.mounted) {
      Navigator.of(d, rootNavigator: true).pop();
    }
    progress.dispose();
    if (tempDownload != null) {
      try {
        await tempDownload.delete();
      } catch (_) {}
    }
    final path = composedPath;
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }
}
