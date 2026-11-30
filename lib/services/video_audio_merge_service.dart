import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

/// Merges a video file with a separate audio track on-device via FFmpeg.
///
/// **Output:** MP4 with video stream copied from [videoPath] and audio re-encoded
/// to AAC from [audioPath]. Output duration follows the **full video length**;
/// if audio is shorter, silence is padded so no video frames are dropped.
///
/// Supported where [ffmpeg_kit_flutter_new_min_gpl] runs: **Android, iOS, macOS**.
/// Not supported on **Web** (throws).
class VideoAudioMergeService {
  VideoAudioMergeService._();

  static String _compactFfmpegDetail(String detail, {int maxChars = 600}) {
    final d = detail.trim();
    if (d.length <= maxChars) return d;
    // Keep the tail where the actual error usually is.
    return '…${d.substring(d.length - maxChars)}';
  }

  static String _cleanFfmpegError(String detail) {
    final lines = detail
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .where((e) => !e.startsWith('ffmpeg version'))
        .where((e) => !e.contains('Copyright (c)'))
        .where((e) => !e.startsWith('built with'))
        .toList();
    if (lines.isEmpty) return _compactFfmpegDetail(detail);
    final tail = lines.length > 12 ? lines.sublist(lines.length - 12) : lines;
    return _compactFfmpegDetail(tail.join('\n'));
  }

  /// iOS encodes H.264 on the hardware encoder (VideoToolbox), which the
  /// bundled FFmpeg is built with. Software x264 runs far below real time on
  /// older iPhones: on an iPhone 7 one picked clip sat on "Optimizing video
  /// size…" for minutes, and every later AI reel step was as slow.
  /// Android keeps libx264.
  static bool get _hardwareH264 => !kIsWeb && Platform.isIOS;

  /// VideoToolbox has no CRF. This average is about what x264 CRF 23 gives
  /// for 1080x1920 phone video, and stays under [pickCompressMaxBitrateKbps].
  static const String _hardwareVideoBitrate = '4500k';

  /// libx264-only options, each followed by its value.
  static const Set<String> _x264OnlyOptions = {
    '-preset',
    '-crf',
    '-level',
    '-tune',
    '-x264-params',
  };

  /// [args] with its libx264 encode moved to VideoToolbox, or null when there
  /// is nothing to move. [hardwareDecode] also decodes the first input in
  /// hardware: worth it for camera files (4K, HEVC), not for our own output.
  static List<String>? _hardwareEncodeArgs(
    List<String> args, {
    bool hardwareDecode = false,
  }) {
    if (!_hardwareH264) return null;
    final codec = args.indexOf('libx264');
    if (codec < 1 || args[codec - 1] != '-c:v') return null;
    final out = <String>[];
    var seenInput = false;
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (_x264OnlyOptions.contains(a)) {
        i++; // and its value
        continue;
      }
      if (i == codec) {
        // FFmpeg's default GOP for this encoder is 12 frames, which spends
        // much of the bitrate on keyframes; 60 is one every 2 s.
        out.addAll(['h264_videotoolbox', '-b:v', _hardwareVideoBitrate, '-g', '60']);
        continue;
      }
      if (a == '-i' && !seenInput) {
        seenInput = true;
        final hasFormat = i >= 2 && args[i - 2] == '-f';
        if (hardwareDecode && !hasFormat) {
          out.addAll(['-hwaccel', 'videotoolbox']);
        }
      }
      out.add(a);
    }
    return out;
  }

  /// Runs an FFmpeg command. On iOS its libx264 encode runs on the hardware
  /// encoder first; if that fails (iOS refuses hardware encoding while the app
  /// is in the background, for one) the command runs again unchanged. Every
  /// encode command passes `-y`, so the rerun overwrites any partial output.
  static Future<FFmpegSession> _execute(
    List<String> args, {
    bool hardwareDecode = false,
  }) async {
    final hardware = _hardwareEncodeArgs(args, hardwareDecode: hardwareDecode);
    if (hardware == null) return FFmpegKit.executeWithArguments(args);
    final session = await FFmpegKit.executeWithArguments(hardware);
    final code = await session.getReturnCode();
    // A cancel comes from a caller's timeout and must not start a second run.
    if (ReturnCode.isSuccess(code) || ReturnCode.isCancel(code)) return session;
    final logs = await session.getAllLogsAsString() ?? '';
    debugPrint(
      '[FFMPEG] hardware encode failed, retrying with libx264: '
      '${_cleanFfmpegError(logs)}',
    );
    return FFmpegKit.executeWithArguments(args);
  }

  /// Max width for measuring / wrapping label text (fits ~1080-wide portrait).
  static const double _labelMaxWrapWidth = 1036;
  static const double _labelTightPadX = 8;
  static const double _labelTightPadY = 6;
  static const int _defaultOverlayBaseWidth = 1080;
  static const int _defaultOverlayBaseHeight = 1920;

  static const String _assetOverlayLocationPng = 'assets/images/location.png';
  static const String _assetOverlayCallPng = 'assets/images/call.png';
  static const String assetFillerVideoPath = 'assets/video/filler_video.mp4';

  /// Default gate for camera/gallery picks: above this file size or effective
  /// bitrate we re-encode once for smaller uploads without heavy quality loss.
  static const int pickCompressMaxSizeMb = 40;
  static const int pickCompressMaxBitrateKbps = 5500;

  /// Conditionally compresses large/high-bitrate videos for safer merge/upload.
  /// Returns original path when compression is not needed.
  static Future<String> compressVideoIfNeeded({
    required String videoPath,
    required Duration duration,
    int maxSizeMb = pickCompressMaxSizeMb,
    int maxBitrateKbps = pickCompressMaxBitrateKbps,
    bool force = false,
  }) async {
    if (kIsWeb) return videoPath;
    final inFile = File(videoPath);
    if (!inFile.existsSync()) return videoPath;

    final sizeBytes = await inFile.length();
    final sizeMb = sizeBytes / (1024 * 1024);
    final secs = duration.inSeconds <= 0 ? 1 : duration.inSeconds;
    final bitrateKbps = ((sizeBytes * 8) / secs / 1000).round();
    final shouldCompress =
        force || sizeMb > maxSizeMb || bitrateKbps > maxBitrateKbps;
    if (!shouldCompress) return videoPath;

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_compressed_${DateTime.now().millisecondsSinceEpoch}.mp4';

    // H.264 main + CRF 23 + `fast` preset: noticeably smaller than typical camera
    // exports while staying visually close to source for short social clips.
    final args = <String>[
      '-y',
      '-i',
      inFile.absolute.path,
      '-vf',
      'scale=1080:1920:force_original_aspect_ratio=decrease,'
          'pad=1080:1920:(ow-iw)/2:(oh-ih)/2:black,format=yuv420p',
      '-c:v',
      'libx264',
      '-profile:v',
      'main',
      '-level',
      '4.0',
      '-preset',
      'fast',
      '-crf',
      '23',
      '-c:a',
      'aac',
      '-b:a',
      '160k',
      '-movflags',
      '+faststart',
      outPath,
    ];
    final session = await _execute(args, hardwareDecode: true);
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getOutput();
      debugPrint('[FFMPEG][compressVideoIfNeeded] failed: $logs');
      return videoPath;
    }
    final out = File(outPath);
    if (!out.existsSync() || out.lengthSync() <= 1024) return videoPath;
    return out.absolute.path;
  }

  static Future<({String path, int width, int height})> _buildBottomLabelRawRgba(
    List<String> lines, {
    double fontSize = 30,
    double maxWrapWidth = _labelMaxWrapWidth,
  }) async {
    if (lines.isEmpty) {
      throw Exception('No overlay lines provided.');
    }
    final overlayText = lines.join('\n');
    final strokePaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeCap = ui.StrokeCap.round
      ..strokeWidth = math.max(4.0, fontSize * 0.16)
      ..color = const ui.Color(0xFFFFFFFF);
    final fillPaint = ui.Paint()..color = const ui.Color(0xFF000000);
    final strokeBuilder = ui.ParagraphBuilder(
          ui.ParagraphStyle(
            textAlign: ui.TextAlign.center,
            fontSize: fontSize,
            fontWeight: ui.FontWeight.w700,
          ),
        )
        ..pushStyle(ui.TextStyle(foreground: strokePaint, height: 1.2))
        ..addText(overlayText);
    final fillBuilder = ui.ParagraphBuilder(
          ui.ParagraphStyle(
            textAlign: ui.TextAlign.center,
            fontSize: fontSize,
            fontWeight: ui.FontWeight.w700,
          ),
        )
        ..pushStyle(ui.TextStyle(foreground: fillPaint, height: 1.2))
        ..addText(overlayText);
    final strokeParagraph = strokeBuilder.build();
    final fillParagraph = fillBuilder.build();

    // Bounded width first so long strings wrap; [longestLine] is the chip width.
    strokeParagraph.layout(ui.ParagraphConstraints(width: maxWrapWidth));
    var innerW = strokeParagraph.longestLine.ceilToDouble();
    if (innerW <= 0) {
      innerW = 1;
    }
    innerW = math.min(innerW, maxWrapWidth);

    strokeParagraph.layout(ui.ParagraphConstraints(width: innerW));
    fillParagraph.layout(ui.ParagraphConstraints(width: innerW));
    final outlineInset = math.max(2.0, strokePaint.strokeWidth / 2);
    final width = (innerW + 2 * _labelTightPadX).ceilToDouble();
    final height =
        (strokeParagraph.height + 2 * _labelTightPadY + (outlineInset * 2))
            .ceilToDouble();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final dx = _labelTightPadX;
    final dy = (height - strokeParagraph.height) / 2;
    final offset = ui.Offset(
      dx,
      dy < (_labelTightPadY + outlineInset) ? (_labelTightPadY + outlineInset) : dy,
    );
    canvas.drawParagraph(strokeParagraph, offset);
    canvas.drawParagraph(fillParagraph, offset);

    final image = await recorder.endRecording().toImage(
      width.toInt(),
      height.toInt(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) {
      throw Exception('Could not create label image for overlay.');
    }
    final bytes = byteData.buffer.asUint8List();
    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_label_${DateTime.now().millisecondsSinceEpoch}.rgba';
    final outFile = File(outPath);
    await outFile.writeAsBytes(Uint8List.fromList(bytes), flush: true);
    return (path: outFile.absolute.path, width: width.toInt(), height: height.toInt());
  }

  static Future<ui.Image?> _loadPngAssetToUiImage(String assetKey) async {
    try {
      final data = await rootBundle.load(assetKey);
      final bytes = data.buffer.asUint8List();
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        return frame.image;
      } finally {
        codec.dispose();
      }
    } catch (e) {
      debugPrint('[FFMPEG][overlay] failed to load asset $assetKey: $e');
      return null;
    }
  }

  /// Fits [img] inside a [box]×[box] square, **top**-aligned; horizontally centered in the column.
  static void _drawPngIconTopCenteredInColumn(
    ui.Canvas canvas,
    ui.Image img,
    double leftX,
    double topY,
    double box,
  ) {
    final sw = img.width.toDouble();
    final sh = img.height.toDouble();
    if (sw <= 0 || sh <= 0 || box <= 0) return;
    final scale = math.min(box / sw, box / sh);
    final dw = sw * scale;
    final dh = sh * scale;
    final dx = leftX + (box - dw) / 2;
    final dy = topY;
    final src = ui.Rect.fromLTWH(0, 0, sw, sh);
    final dst = ui.Rect.fromLTWH(dx, dy, dw, dh);
    canvas.drawImageRect(
      img,
      src,
      dst,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  }

  /// Fallback if [location.png] fails to decode.
  static void _drawMapPinIcon(ui.Canvas canvas, ui.Offset topLeft, double size) {
    if (size <= 0) return;
    canvas.save();
    canvas.translate(topLeft.dx, topLeft.dy);
    canvas.scale(size / 100.0);
    final pin = ui.Path();
    pin.moveTo(50, 4);
    pin.cubicTo(78, 4, 94, 26, 94, 48);
    pin.cubicTo(94, 72, 50, 100, 50, 100);
    pin.cubicTo(50, 100, 6, 72, 6, 48);
    pin.cubicTo(6, 26, 22, 4, 50, 4);
    pin.close();
    canvas.drawPath(pin, ui.Paint()..color = const ui.Color(0xFFE53935));
    canvas.drawPath(
      pin,
      ui.Paint()
        ..color = const ui.Color(0xFFFFFFFF)
        ..style = ui.PaintingStyle.stroke
        ..strokeJoin = ui.StrokeJoin.round
        ..strokeWidth = 3.2,
    );
    canvas.drawCircle(
      const ui.Offset(50, 40),
      10,
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      const ui.Offset(50, 40),
      5.5,
      ui.Paint()..color = const ui.Color(0xFFC62828),
    );
    canvas.restore();
  }

  /// Fallback if [call.png] fails to decode.
  static void _drawCallIcon(ui.Canvas canvas, ui.Offset topLeft, double size) {
    if (size <= 0) return;
    canvas.save();
    canvas.translate(topLeft.dx, topLeft.dy);
    canvas.scale(size / 100.0);

    // Single smooth arc: left ear → right mouth (opens to the right), like a phone tube.
    final tube = ui.Path();
    tube.moveTo(20, 18);
    tube.quadraticBezierTo(92, 50, 20, 82);

    final whiteOutline = ui.Paint()
      ..color = const ui.Color(0xFFFFFFFF)
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeWidth = 26;
    final greenFill = ui.Paint()
      ..color = const ui.Color(0xFF16A34A)
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeWidth = 18;

    canvas.drawPath(tube, whiteOutline);
    canvas.drawPath(tube, greenFill);
    canvas.restore();
  }

  /// Address / contact rows: [location.png] / [call.png] from assets + outlined text.
  /// Icons are **top-aligned** with the text block (first line starts with icon top).
  static Future<({String path, int width, int height})>
      _buildAddressContactIconRowsRawRgba({
    required String trimmedAddress,
    required String trimmedContact,
    required double fontSize,
    required double maxWrapWidth,
  }) async {
    final rows = <({String text, bool isAddress})>[];
    if (trimmedAddress.isNotEmpty) {
      rows.add((text: trimmedAddress, isAddress: true));
    }
    if (trimmedContact.isNotEmpty) {
      rows.add((text: trimmedContact, isAddress: false));
    }
    if (rows.isEmpty) {
      throw Exception('No overlay rows provided.');
    }

    ui.Image? locationImage;
    ui.Image? callImage;
    ui.Image? composedImage;
    try {
      locationImage = await _loadPngAssetToUiImage(_assetOverlayLocationPng);
      callImage = await _loadPngAssetToUiImage(_assetOverlayCallPng);

      final strokeWidth = math.max(4.0, fontSize * 0.16);
      final strokePaint = ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeJoin = ui.StrokeJoin.round
        ..strokeCap = ui.StrokeCap.round
        ..strokeWidth = strokeWidth
        ..color = const ui.Color(0xFFFFFFFF);
      final fillPaint = ui.Paint()..color = const ui.Color(0xFF000000);
      final outlineInset = math.max(2.0, strokeWidth / 2);

      final iconSize = (fontSize * 1.12).clamp(24.0, 88.0);
      final iconGap = fontSize * 0.3;
      final iconCol = iconSize + iconGap;
      final rowGap = fontSize * 0.22;

      final textMaxW = math.max(
        80.0,
        maxWrapWidth - 2 * _labelTightPadX - iconCol - 2 * outlineInset,
      );

      final strokeParagraphs = <ui.Paragraph>[];
      final fillParagraphs = <ui.Paragraph>[];
      final rowHeights = <double>[];
      final rowInnerWidths = <double>[];

      for (final row in rows) {
        final strokeBuilder = ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: ui.TextAlign.left,
                fontSize: fontSize,
                fontWeight: ui.FontWeight.w700,
              ),
            )
            ..pushStyle(ui.TextStyle(foreground: strokePaint, height: 1.2))
            ..addText(row.text);
        final fillBuilder = ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: ui.TextAlign.left,
                fontSize: fontSize,
                fontWeight: ui.FontWeight.w700,
              ),
            )
            ..pushStyle(ui.TextStyle(foreground: fillPaint, height: 1.2))
            ..addText(row.text);
        final sp = strokeBuilder.build();
        final fp = fillBuilder.build();
        sp.layout(ui.ParagraphConstraints(width: textMaxW));
        fp.layout(ui.ParagraphConstraints(width: textMaxW));
        final textW = math.min(textMaxW, math.max(sp.longestLine, 1.0));
        final rw = iconCol + textW;
        final rh = math.max(iconSize, sp.height);
        strokeParagraphs.add(sp);
        fillParagraphs.add(fp);
        rowHeights.add(rh);
        rowInnerWidths.add(rw);
      }

      final innerW = rowInnerWidths.reduce(math.max);
      final innerH = rowHeights.fold<double>(
            0,
            (a, b) => a + b,
          ) +
          (rows.length > 1 ? rowGap * (rows.length - 1) : 0);

      final width = (innerW + 2 * _labelTightPadX + 2 * outlineInset).ceilToDouble();
      final height =
          (innerH + 2 * _labelTightPadY + 2 * outlineInset).ceilToDouble();

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      var y = _labelTightPadY + outlineInset;
      final leftX = _labelTightPadX + outlineInset;

      for (var i = 0; i < rows.length; i++) {
        final rh = rowHeights[i];
        final sp = strokeParagraphs[i];
        final fp = fillParagraphs[i];
        final iconY = y;
        final textY = y;
        if (rows[i].isAddress) {
          if (locationImage != null) {
            _drawPngIconTopCenteredInColumn(
              canvas,
              locationImage,
              leftX,
              iconY,
              iconSize,
            );
          } else {
            _drawMapPinIcon(canvas, ui.Offset(leftX, iconY), iconSize);
          }
        } else {
          if (callImage != null) {
            _drawPngIconTopCenteredInColumn(
              canvas,
              callImage,
              leftX,
              iconY,
              iconSize,
            );
          } else {
            _drawCallIcon(canvas, ui.Offset(leftX, iconY), iconSize);
          }
        }
        final textX = leftX + iconCol;
        canvas.drawParagraph(sp, ui.Offset(textX, textY));
        canvas.drawParagraph(fp, ui.Offset(textX, textY));
        y += rh + (i < rows.length - 1 ? rowGap : 0);
      }

      composedImage = await recorder.endRecording().toImage(
        width.toInt(),
        height.toInt(),
      );
      final byteData =
          await composedImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) {
        throw Exception('Could not create address/contact label image for overlay.');
      }
      final bytes = byteData.buffer.asUint8List();
      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/reel_label_addr_${DateTime.now().millisecondsSinceEpoch}.rgba';
      final outFile = File(outPath);
      await outFile.writeAsBytes(Uint8List.fromList(bytes), flush: true);
      return (path: outFile.absolute.path, width: width.toInt(), height: height.toInt());
    } finally {
      locationImage?.dispose();
      callImage?.dispose();
      composedImage?.dispose();
    }
  }

  /// Probes the duration of any media file (audio or video) via FFmpeg.
  /// Returns duration in milliseconds, or null if it cannot be determined.
  static Future<int?> probeMediaDurationMs(String path) async {
    try {
      final session = await _execute(['-i', path])
          .timeout(const Duration(seconds: 12));
      final logs =
          await session.getAllLogsAsString() ?? await session.getOutput() ?? '';
      return _parseDurationMsFromFfmpegInfoLog(logs);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _probeHasAudioStream(String path) async {
    try {
      final session = await _execute(['-i', path])
          .timeout(const Duration(seconds: 12));
      final logs =
          await session.getAllLogsAsString() ?? await session.getOutput() ?? '';
      return RegExp(r'\bAudio:\s').hasMatch(logs);
    } catch (_) {
      return false;
    }
  }

  static int? _parseDurationMsFromFfmpegInfoLog(String logs) {
    final m = RegExp(
      r'Duration:\s*(\d+):(\d{2}):(\d{2})\.(\d{2})',
    ).firstMatch(logs);
    if (m == null) return null;
    final h = int.tryParse(m.group(1)!) ?? 0;
    final min = int.tryParse(m.group(2)!) ?? 0;
    final s = int.tryParse(m.group(3)!) ?? 0;
    final frac = int.tryParse(m.group(4)!) ?? 0;
    return ((h * 60 + min) * 60 + s) * 1000 + frac * 10;
  }

  /// Probes dimensions + optional duration (ms) from `ffmpeg -i` stderr.
  static Future<({int width, int height, int? durationMs})?> _probeVideoMeta(
    String inputPath,
  ) async {
    final args = <String>['-i', inputPath];
    try {
      final session = await _execute(args).timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          FFmpegKit.cancel();
          return Future.error(Exception('Video dimension probe timed out'));
        },
      );
      final logs =
          await session.getAllLogsAsString() ?? await session.getOutput() ?? '';
      if (logs.trim().isEmpty) return null;
      final match = RegExp(r'(\d{2,5})x(\d{2,5})').firstMatch(logs);
      if (match == null) return null;
      final w = int.tryParse(match.group(1) ?? '');
      final h = int.tryParse(match.group(2) ?? '');
      if (w == null || h == null || w <= 0 || h <= 0) return null;
      final durationMs = _parseDurationMsFromFfmpegInfoLog(logs);
      return (width: w, height: h, durationMs: durationMs);
    } catch (_) {
      return null;
    }
  }

  /// Probes source video dimensions via FFmpeg stderr output.
  ///
  /// Returns null when dimensions cannot be parsed quickly; caller should use
  /// reasonable defaults in that case.
  static Future<({int width, int height})?> _probeVideoDimensions(
    String inputPath,
  ) async {
    final meta = await _probeVideoMeta(inputPath);
    if (meta == null) return null;
    return (width: meta.width, height: meta.height);
  }

  static Future<void> _runLogoOverlayFfmpegAsync({
    required List<String> args,
    required int? durationMs,
    required void Function(double p)? onProgress,
  }) async {
    // Use executeWithArguments (awaitable Future) instead of the callback-based
    // executeWithArgumentsAsync. The async variant can silently hang when the
    // FFmpegKit event channel has a null event sink — the completion callback
    // never fires even though FFmpeg finished, leaving the caller blocked until
    // the 3-minute timeout. executeWithArguments resolves reliably.
    Timer? creepTimer;
    var creep = 0.14;
    var lastReported = 0.0;

    void report(double p) {
      final v = p.clamp(0.0, 0.999);
      if (v <= lastReported) return;
      lastReported = v;
      onProgress?.call(v);
    }

    creepTimer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      creep = math.min(creep + 0.012, 0.94);
      report(creep);
    });

    try {
      final session = await _execute(args).timeout(
        const Duration(seconds: 180),
        onTimeout: () {
          FFmpegKit.cancel();
          throw Exception('Logo overlay timed out');
        },
      );
      creepTimer.cancel();
      final returnCode = await session.getReturnCode().timeout(
        const Duration(seconds: 30),
      );
      if (!ReturnCode.isSuccess(returnCode)) {
        final outLog =
            await session.getAllLogsAsString() ??
            await session.getOutput() ??
            '';
        throw Exception('Logo overlay failed: ${_cleanFfmpegError(outLog)}');
      }
    } finally {
      creepTimer.cancel();
    }
  }

  /// Returns absolute path to the merged MP4 in the app temp directory.
  /// Merges video with AI audio only. The address/contact label is applied via
  /// [applyDrawTextHelloWorldOverlay] after this step, in the app.
  static Future<String> mergeVideoWithAudio({
    required String videoPath,
    required String audioPath,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Video + audio merge is not available on web.');
    }

    final videoFile = File(videoPath);
    final audioFile = File(audioPath);
    if (!videoFile.existsSync()) {
      throw Exception('Video file not found: $videoPath');
    }
    if (!audioFile.existsSync()) {
      throw Exception('Audio file not found: $audioPath');
    }

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_merged_${DateTime.now().millisecondsSinceEpoch}.mp4';

    // Fast path: video is already H.264 from prior normalize steps — copy stream,
    // encode audio only. apad extends audio with silence so the full video plays
    // even when audio ends before the video. Falls back to full re-encode when
    // copy is rejected.
    final copyArgs = <String>[
      '-y',
      '-i',
      videoFile.absolute.path,
      '-i',
      audioFile.absolute.path,
      '-map',
      '0:v:0',
      '-map',
      '1:a:0',
      '-map_metadata',
      '-1',
      '-map_chapters',
      '-1',
      '-c:v',
      'copy',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-af',
      'apad',
      '-shortest',
      outPath,
    ];

    debugPrint('[FFMPEG][mergeVideoWithAudio] copy ${copyArgs.join(' ')}');
    try {
      final copySession = await _execute(copyArgs).timeout(
        const Duration(seconds: 120),
        onTimeout: () {
          FFmpegKit.cancel();
          throw Exception('Merge copy timed out');
        },
      );
      final copyCode = await copySession.getReturnCode().timeout(
        const Duration(seconds: 120),
      );
      if (ReturnCode.isSuccess(copyCode)) {
        final copyOut = File(outPath);
        if (copyOut.existsSync()) {
          debugPrint('[FFMPEG][mergeVideoWithAudio] stream copy OK');
          return copyOut.absolute.path;
        }
      }
      final copyLogs =
          await copySession.getAllLogsAsString() ??
          await copySession.getOutput() ??
          '';
      debugPrint(
        '[FFMPEG][mergeVideoWithAudio] copy failed -> re-encode: '
        '${_compactFfmpegDetail(copyLogs)}',
      );
    } catch (e) {
      debugPrint('[FFMPEG][mergeVideoWithAudio] copy path error: $e');
    }

    final args = <String>[
      '-y',
      '-i',
      videoFile.absolute.path,
      '-i',
      audioFile.absolute.path,
      '-filter_complex',
      '[1:a]apad[a]',
      '-map',
      '0:v:0',
      '-map',
      '[a]',
      '-map_metadata',
      '-1',
      '-map_chapters',
      '-1',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-shortest',
      outPath,
    ];

    debugPrint('[FFMPEG][mergeVideoWithAudio] command: ${args.join(' ')}');
    ReturnCode? returnCode;
    dynamic session;
    try {
      session = await _execute(args).timeout(
        const Duration(seconds: 120),
        onTimeout: () {
          FFmpegKit.cancel();
          throw Exception('Merge timed out');
        },
      );
      returnCode = await session
          .getReturnCode()
          .timeout(const Duration(seconds: 120));
    } catch (e) {
      // Fallback: keep original video stream and replace only audio.
      final fallbackOutPath =
          '${dir.path}/reel_merged_fallback_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final fallbackArgs = <String>[
        '-y',
        '-i',
        videoFile.absolute.path,
        '-i',
        audioFile.absolute.path,
        '-map',
        '0:v:0',
        '-map',
        '1:a:0',
        '-map_metadata',
        '-1',
        '-map_chapters',
        '-1',
        '-c:v',
        'copy',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        '-af',
        'apad',
        '-shortest',
        fallbackOutPath,
      ];
      debugPrint(
        '[FFMPEG][mergeVideoWithAudio] primary failed ($e), fallback command: ${fallbackArgs.join(' ')}',
      );
      final fallbackSession = await _execute(
        fallbackArgs,
      ).timeout(
        const Duration(seconds: 90),
        onTimeout: () {
          FFmpegKit.cancel();
          throw Exception('Merge fallback timed out');
        },
      );
      final fallbackCode = await fallbackSession.getReturnCode();
      if (!ReturnCode.isSuccess(fallbackCode)) {
        final logs = await fallbackSession.getOutput();
        final fallback = await fallbackSession.getAllLogsAsString() ?? '';
        final detail = (logs != null && logs.isNotEmpty)
            ? logs
            : (fallback.isNotEmpty
                  ? fallback
                  : 'code=${fallbackCode?.getValue()}');
        throw Exception('Merge failed: ${_cleanFfmpegError(detail)}');
      }
      final fallbackOut = File(fallbackOutPath);
      if (!fallbackOut.existsSync()) {
        throw Exception('Merge fallback succeeded but output is missing.');
      }
      return fallbackOut.absolute.path;
    }
    debugPrint(
      '[FFMPEG][mergeVideoWithAudio] returnCode=${returnCode?.getValue()} success=${ReturnCode.isSuccess(returnCode)}',
    );
    if (!ReturnCode.isSuccess(returnCode)) {
      // Primary finished but returned an unsuccessful return code.
      // Use fallback so the UI never gets stuck.
      final fallbackOutPath =
          '${dir.path}/reel_merged_fallback_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final fallbackArgs = <String>[
        '-y',
        '-i',
        videoFile.absolute.path,
        '-i',
        audioFile.absolute.path,
        '-map',
        '0:v:0',
        '-map',
        '1:a:0',
        '-map_metadata',
        '-1',
        '-map_chapters',
        '-1',
        '-c:v',
        'copy',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        '-af',
        'apad',
        '-shortest',
        fallbackOutPath,
      ];

      debugPrint(
        '[FFMPEG][mergeVideoWithAudio] primary returnCode not success -> fallback merge',
      );
      final fallbackSession = await _execute(
        fallbackArgs,
      ).timeout(
        const Duration(seconds: 90),
        onTimeout: () {
          FFmpegKit.cancel();
          throw Exception('Merge fallback timed out (returnCode path)');
        },
      );
      final fallbackCode = await fallbackSession.getReturnCode();
      if (!ReturnCode.isSuccess(fallbackCode)) {
        final logs = await fallbackSession.getOutput();
        final fallbackLogs = await fallbackSession.getAllLogsAsString() ?? '';
        final detail = (logs != null && logs.isNotEmpty)
            ? logs
            : (fallbackLogs.isNotEmpty
                ? fallbackLogs
                : 'code=${fallbackCode?.getValue()}');
        throw Exception('Merge failed: ${_cleanFfmpegError(detail)}');
      }

      final fallbackOut = File(fallbackOutPath);
      if (!fallbackOut.existsSync()) {
        throw Exception('Merge fallback succeeded but output is missing.');
      }
      return fallbackOut.absolute.path;
    }
    final successLogs = await session.getOutput();
    if (successLogs != null && successLogs.trim().isNotEmpty) {
      debugPrint('[FFMPEG][mergeVideoWithAudio] output:\n$successLogs');
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Merge reported success but output file is missing.');
    }
    return out.absolute.path;
  }

  /// Puts an **address + contact** label on the video when at least one value
  /// is available. If both values are missing, returns [inputPath] unchanged.
  ///
  /// **Why not `drawtext`?** Many mobile `ffmpeg_kit` builds ship **without** the
  /// `drawtext` / FreeType stack, and Android also needs an explicit TTF. That
  /// made `-vf drawtext=...` fail or show nothing. We instead draw icons + text with
  /// Flutter [Canvas] (see [_buildAddressContactIconRowsRawRgba]) and composite with the
  /// reliable `overlay` filter, preserving audio with `-c:a copy`.
  static Future<String> applyDrawTextHelloWorldOverlay({
    required String inputPath,
    String? address,
    String? contact,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Video text overlay is not available on web.');
    }
    final videoFile = File(inputPath);
    if (!videoFile.existsSync()) {
      throw Exception('Input video not found: $inputPath');
    }
    final trimmedAddress = address?.trim() ?? '';
    final trimmedContact = contact?.trim() ?? '';
    if (trimmedAddress.isEmpty && trimmedContact.isEmpty) {
      return inputPath;
    }
    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_hello_overlay_${DateTime.now().millisecondsSinceEpoch}.mp4';

    final dims = await _probeVideoDimensions(videoFile.absolute.path);
    final sourceWidth = dims?.width ?? _defaultOverlayBaseWidth;
    final sourceHeight = dims?.height ?? _defaultOverlayBaseHeight;
    final widthScale = sourceWidth / _defaultOverlayBaseWidth;
    final heightScale = sourceHeight / _defaultOverlayBaseHeight;

    // Keep legacy look on 1080x1920 while scaling on other resolutions.
    final overlayBottomPadPx = (300 * heightScale).round().clamp(120, 720);
    final fontSize = (56 * heightScale).clamp(30.0, 92.0);
    final wrapMaxWidth = (1036 * widthScale).clamp(260.0, 1600.0);
    final labelData = await _buildAddressContactIconRowsRawRgba(
      trimmedAddress: trimmedAddress,
      trimmedContact: trimmedContact,
      fontSize: fontSize,
      maxWrapWidth: wrapMaxWidth,
    );

    // Second input: looped RGBA strip; -shortest ends with main video.
    final args = <String>[
      '-y',
      '-i',
      videoFile.absolute.path,
      '-stream_loop',
      '-1',
      '-f',
      'rawvideo',
      '-pixel_format',
      'rgba',
      '-video_size',
      '${labelData.width}x${labelData.height}',
      '-framerate',
      '1',
      '-i',
      labelData.path,
      '-filter_complex',
      '[0:v][1:v]overlay=(W-w)/2:H-h-$overlayBottomPadPx:format=auto[v]',
      '-map',
      '[v]',
      '-map',
      '0:a:0',
      '-c:a',
      'copy',
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      '-shortest',
      outPath,
    ];

    debugPrint(
      '[FFMPEG][applyDrawTextHelloWorldOverlay] '
      'src=${sourceWidth}x$sourceHeight '
      'font=${fontSize.toStringAsFixed(1)} '
      'pad=$overlayBottomPadPx '
      'wrap=${wrapMaxWidth.toStringAsFixed(1)}',
    );
    debugPrint('[FFMPEG][applyDrawTextHelloWorldOverlay] ${args.join(' ')}');
    final session = await _execute(args).timeout(
      const Duration(seconds: 180),
      onTimeout: () {
        FFmpegKit.cancel();
        throw Exception('Address/contact overlay timed out');
      },
    );
    final returnCode = await session.getReturnCode();
    try {
      await File(labelData.path).delete();
    } catch (_) {}
    if (!ReturnCode.isSuccess(returnCode)) {
      final outLog =
          await session.getAllLogsAsString() ?? await session.getOutput() ?? '';
      throw Exception('Text overlay failed: ${_cleanFfmpegError(outLog)}');
    }
    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Text overlay output file missing');
    }
    return out.absolute.path;
  }

  static const ui.Color _reelTitleBlack = ui.Color(0xFF000000);

  /// Full-width top strip matching listing detail: white 50% bg + orange title.
  static Future<({String path, int width, int height})> _buildTopTitleStripRawRgba({
    required String title,
    required int videoWidth,
    required double widthScale,
    required double heightScale,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw Exception('Title is empty.');
    }

    final padY = (14 * heightScale).clamp(8.0, 48.0);
    // 52 * 1.5 = 78 — 1.5× the original size.
    final fontSize = (78 * heightScale).clamp(42.0, 132.0);
    final layoutW = videoWidth.toDouble();

    final paragraph = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign: ui.TextAlign.center,
        textDirection: ui.TextDirection.ltr,
        fontSize: fontSize,
        fontWeight: ui.FontWeight.w800,
        maxLines: 2,
        ellipsis: '…',
      ),
    )
      ..pushStyle(
        ui.TextStyle(
          color: _reelTitleBlack,
          height: 1.18,
        ),
      )
      ..addText(trimmed);
    final built = paragraph.build()
      ..layout(ui.ParagraphConstraints(width: layoutW));

    final width = videoWidth;
    final height = math.max(1, (padY * 2 + built.height).ceil());

    ui.Image? composedImage;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      );
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..color = const ui.Color(0x80FFFFFF),
      );
      // Full-width centered layout (matches listing detail title strip).
      canvas.drawParagraph(built, ui.Offset(0, padY));

      composedImage = await recorder.endRecording().toImage(width, height);
      final byteData =
          await composedImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) {
        throw Exception('Could not create title strip image for overlay.');
      }
      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/reel_title_strip_${DateTime.now().millisecondsSinceEpoch}.rgba';
      await File(outPath).writeAsBytes(
        byteData.buffer.asUint8List(),
        flush: true,
      );
      return (path: outPath, width: width, height: height);
    } finally {
      composedImage?.dispose();
    }
  }

  /// Bakes a listing-detail-style title strip at the top of [inputPath].
  /// Returns [inputPath] unchanged when [title] is empty.
  static Future<String> applyTopReelTitleStripOverlay({
    required String inputPath,
    required String title,
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Title overlay is not available on web.');
    }
    final trimmed = title.trim();
    if (trimmed.isEmpty) return inputPath;

    final videoFile = File(inputPath);
    if (!videoFile.existsSync()) {
      throw Exception('Input video not found: $inputPath');
    }

    onProgress?.call(0.03);

    final meta = await _probeVideoMeta(videoFile.absolute.path);
    final sourceWidth = meta?.width ?? _defaultOverlayBaseWidth;
    final sourceHeight = meta?.height ?? _defaultOverlayBaseHeight;
    final durationMs = meta?.durationMs;
    final widthScale = sourceWidth / _defaultOverlayBaseWidth;
    final heightScale = sourceHeight / _defaultOverlayBaseHeight;

    final labelData = await _buildTopTitleStripRawRgba(
      title: trimmed,
      videoWidth: sourceWidth,
      widthScale: widthScale,
      heightScale: heightScale,
    );

    onProgress?.call(0.08);

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_title_overlay_${DateTime.now().millisecondsSinceEpoch}.mp4';

    final args = <String>[
      '-y',
      '-i',
      videoFile.absolute.path,
      '-stream_loop',
      '-1',
      '-f',
      'rawvideo',
      '-pixel_format',
      'rgba',
      '-video_size',
      '${labelData.width}x${labelData.height}',
      '-framerate',
      '1',
      '-i',
      labelData.path,
      '-filter_complex',
      '[0:v][1:v]overlay=0:${(192 * heightScale).round()}:format=auto[v]',
      '-map',
      '[v]',
      '-map',
      '0:a?',
      '-c:a',
      'copy',
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      '-shortest',
      outPath,
    ];

    debugPrint(
      '[FFMPEG][applyTopReelTitleStripOverlay] '
      'src=${sourceWidth}x$sourceHeight '
      'strip=${labelData.width}x${labelData.height} '
      'title=${trimmed.length > 48 ? '${trimmed.substring(0, 48)}…' : trimmed}',
    );
    debugPrint('[FFMPEG][applyTopReelTitleStripOverlay] ${args.join(' ')}');

    try {
      await _runLogoOverlayFfmpegAsync(
        args: args,
        durationMs: durationMs,
        onProgress: onProgress,
      );
    } finally {
      try {
        await File(labelData.path).delete();
      } catch (_) {}
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Title overlay output file missing');
    }
    return out.absolute.path;
  }

  /// Decodes a PNG (e.g. from [rootBundle]), scales to [targetLogoWidth], and
  /// writes a raw RGBA strip for FFmpeg [overlay] (same pattern as address/contact).
  static Future<({String path, int width, int height})> _buildLogoRawRgbaFromPngBytes({
    required Uint8List pngBytes,
    required int targetLogoWidth,
    required double opacity,
  }) async {
    if (pngBytes.isEmpty) {
      throw Exception('Logo bytes are empty.');
    }
    final tw0 = math.max(1, targetLogoWidth);
    final codec = await ui.instantiateImageCodec(pngBytes);
    try {
      final frame = await codec.getNextFrame();
      final src = frame.image;
      try {
        final sw = src.width;
        final sh = src.height;
        if (sw <= 0 || sh <= 0) {
          throw Exception('Invalid logo image dimensions.');
        }
        // Scale to [tw0] (e.g. 15% of frame width), including upscale for small PNGs.
        final tw = tw0;
        final th = math.max(1, (sh * tw / sw).round());
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        final srcRect = ui.Rect.fromLTWH(0, 0, sw.toDouble(), sh.toDouble());
        final dstRect = ui.Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble());
        canvas.drawImageRect(
          src,
          srcRect,
          dstRect,
          ui.Paint()..filterQuality = ui.FilterQuality.medium,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(tw, th);
        try {
          final byteData =
              await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (byteData == null) {
            throw Exception('Could not read logo as RGBA.');
          }
          final bytes = Uint8List.fromList(byteData.buffer.asUint8List());
          final o = opacity.clamp(0.0, 1.0);
          if (o < 1.0) {
            for (var i = 3; i < bytes.length; i += 4) {
              bytes[i] = (bytes[i] * o).round().clamp(0, 255);
            }
          }
          final dir = await getTemporaryDirectory();
          final outPath =
              '${dir.path}/reel_logo_rgba_${DateTime.now().millisecondsSinceEpoch}.rgba';
          final outFile = File(outPath);
          await outFile.writeAsBytes(bytes, flush: true);
          return (path: outFile.absolute.path, width: tw, height: th);
        } finally {
          image.dispose();
        }
      } finally {
        src.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  /// Composites a **PNG logo** at the **bottom-right** using FFmpeg [overlay] +
  /// a looped raw RGBA second input — same approach as
  /// [applyDrawTextHelloWorldOverlay] (Canvas → RGBA → overlay).
  ///
  /// [logoPngBytes] should be a full PNG file (e.g. from `rootBundle.load`).
  /// [onProgress] receives **0.0–1.0**; during encode it is driven by FFmpeg
  /// statistics when duration is known, otherwise by a smooth timer fallback.
  static Future<String> applyBottomRightPngLogoOverlay({
    required String inputPath,
    required Uint8List logoPngBytes,
    double margin = 24.0,
    double widthPercent = 0.15,
    double opacity = 0.8,
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Logo overlay is not available on web.');
    }
    final videoFile = File(inputPath);
    if (!videoFile.existsSync()) {
      throw Exception('Input video not found: $inputPath');
    }

    onProgress?.call(0.03);

    final meta = await _probeVideoMeta(videoFile.absolute.path);
    final sourceWidth = meta?.width ?? _defaultOverlayBaseWidth;
    final sourceHeight = meta?.height ?? _defaultOverlayBaseHeight;
    final durationMs = meta?.durationMs;
    final widthScale = sourceWidth / _defaultOverlayBaseWidth;
    final heightScale = sourceHeight / _defaultOverlayBaseHeight;
    final marginPx =
        (margin * math.min(widthScale, heightScale)).round().clamp(8, 96);
    final maxLogoW = math.max(32, sourceWidth - 2 * marginPx);
    final targetLogoW = math.min(
      math.max(32, (sourceWidth * widthPercent).round()),
      maxLogoW,
    );

    final labelData = await _buildLogoRawRgbaFromPngBytes(
      pngBytes: logoPngBytes,
      targetLogoWidth: targetLogoW,
      opacity: opacity,
    );

    onProgress?.call(0.07);

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_logo_overlay_${DateTime.now().millisecondsSinceEpoch}.mp4';

    // Right, vertically centered: `W`/`H` = main video, `w`/`h` = overlay.
    final overlayExpr = 'W-w-$marginPx:(H-h)/2';

    final args = <String>[
      '-y',
      '-i',
      videoFile.absolute.path,
      '-stream_loop',
      '-1',
      '-f',
      'rawvideo',
      '-pixel_format',
      'rgba',
      '-video_size',
      '${labelData.width}x${labelData.height}',
      '-framerate',
      '1',
      '-i',
      labelData.path,
      '-filter_complex',
      '[0:v][1:v]overlay=$overlayExpr:format=auto[v]',
      '-map',
      '[v]',
      '-map',
      '0:a?',
      '-c:a',
      'copy',
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      '-shortest',
      outPath,
    ];

    debugPrint(
      '[FFMPEG][applyBottomRightPngLogoOverlay] '
      'src=${sourceWidth}x$sourceHeight '
      'durMs=$durationMs '
      'logo=${labelData.width}x${labelData.height} '
      'overlay=$overlayExpr',
    );
    debugPrint('[FFMPEG][applyBottomRightPngLogoOverlay] ${args.join(' ')}');

    try {
      await _runLogoOverlayFfmpegAsync(
        args: args,
        durationMs: durationMs,
        onProgress: onProgress,
      );
    } finally {
      try {
        await File(labelData.path).delete();
      } catch (_) {}
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Logo overlay output file missing');
    }
    onProgress?.call(1.0);
    return out.absolute.path;
  }

  /// Exports a copy of [videoPath] with a bottom overlay label baked in.
  /// Result is written to app documents directory for easy testing.
  static Future<String> exportVideoWithBottomLabel({
    required String videoPath,
    String overlayText = 'Mayur Jain',
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Video export is not available on web.');
    }
    final videoFile = File(videoPath);
    if (!videoFile.existsSync()) {
      throw Exception('Video file not found: $videoPath');
    }

    final docs = await getApplicationDocumentsDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final outPath = '${docs.path}/reel_export_$ts.mp4';

    final labelData = await _buildBottomLabelRawRgba([overlayText]);

    final args = <String>[
      '-y',
      '-i',
      videoFile.absolute.path,
      '-map_metadata',
      '-1',
      '-stream_loop',
      '-1',
      '-f',
      'rawvideo',
      '-pixel_format',
      'rgba',
      '-video_size',
      '${labelData.width}x${labelData.height}',
      '-framerate',
      '1',
      '-i',
      labelData.path,
      '-filter_complex',
      '[0:v][1:v]overlay=(W-w)/2:H-h-40:format=auto[v]',
      '-map',
      '[v]',
      '-map',
      '0:a?',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      outPath,
    ];

    final session = await _execute(args);
    final returnCode = await session.getReturnCode();
    try {
      await File(labelData.path).delete();
    } catch (_) {}
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getOutput();
      final fallback = await session.getAllLogsAsString() ?? '';
      final detail = (logs != null && logs.isNotEmpty)
          ? logs
          : (fallback.isNotEmpty ? fallback : 'code=${returnCode?.getValue()}');
      throw Exception('Export failed: ${_cleanFfmpegError(detail)}');
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Export reported success but output file is missing.');
    }
    return out.absolute.path;
  }

  /// Concatenates multiple MP4 videos in sequence into one MP4.
  ///
  /// Uses FFmpeg concat demuxer with stream copy for speed. All inputs should
  /// have compatible codecs/resolution/framerate.
  static Future<String> concatVideos(List<String> videoPaths) async {
    if (kIsWeb) {
      throw UnsupportedError('Video concatenation is not available on web.');
    }
    if (videoPaths.isEmpty) {
      throw Exception('No videos selected for concatenation.');
    }

    final files = <File>[];
    for (final p in videoPaths) {
      final f = File(p);
      if (!f.existsSync()) {
        throw Exception('Video file not found: $p');
      }
      files.add(f);
    }

    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final listPath = '${dir.path}/reel_concat_list_$ts.txt';
    final outPath = '${dir.path}/reel_concat_$ts.mp4';

    final listFile = File(listPath);
    final listBody = files
        .map((f) => "file '${f.absolute.path.replaceAll("'", "'\\''")}'")
        .join('\n');
    await listFile.writeAsString(listBody);

    final args = <String>[
      '-y',
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      listFile.absolute.path,
      '-c',
      'copy',
      outPath,
    ];

    final session = await _execute(args);
    final returnCode = await session.getReturnCode();
    try {
      await listFile.delete();
    } catch (_) {}
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getOutput();
      final fallback = await session.getAllLogsAsString() ?? '';
      final detail = (logs != null && logs.isNotEmpty)
          ? logs
          : (fallback.isNotEmpty ? fallback : 'code=${returnCode?.getValue()}');
      throw Exception('Video concat failed: ${_cleanFfmpegError(detail)}');
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Concat reported success but output file is missing.');
    }
    return out.absolute.path;
  }

  /// Fallback concat: re-encodes inputs to ensure compatibility and concatenates
  /// video streams only (audio is dropped because we add voiceover later).
  static Future<String> concatVideosReencode(List<String> videoPaths) async {
    if (kIsWeb) {
      throw UnsupportedError('Video concatenation is not available on web.');
    }
    if (videoPaths.isEmpty) {
      throw Exception('No videos selected for concatenation.');
    }

    final files = <File>[];
    for (final p in videoPaths) {
      final f = File(p);
      if (!f.existsSync()) {
        throw Exception('Video file not found: $p');
      }
      files.add(f);
    }

    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final listPath = '${dir.path}/reel_concat_reencode_list_$ts.txt';
    final outPath = '${dir.path}/reel_concat_reencode_$ts.mp4';

    // Use concat demuxer then re-encode as a single stream.
    // This is more robust than stream-copy concat when inputs differ.
    final listFile = File(listPath);
    final listBody = files
        .map((f) => "file '${f.absolute.path.replaceAll("'", "'\\''")}'")
        .join('\n');
    await listFile.writeAsString(listBody);

    final args = <String>[
      '-y',
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      listFile.absolute.path,
      // Drop original audio; we'll add voiceover later.
      '-an',
      // Ensure even dimensions + compatible pixel format.
      '-vf',
      'scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-movflags',
      '+faststart',
      outPath,
    ];

    final session = await _execute(args);
    final returnCode = await session.getReturnCode();
    try {
      await listFile.delete();
    } catch (_) {}
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getOutput();
      final fallback = await session.getAllLogsAsString() ?? '';
      final detail = (logs != null && logs.isNotEmpty)
          ? logs
          : (fallback.isNotEmpty ? fallback : 'code=${returnCode?.getValue()}');
      throw Exception(
        'Video concat (re-encode) failed: ${_cleanFfmpegError(detail)}',
      );
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Concat reported success but output file is missing.');
    }
    return out.absolute.path;
  }

  /// Prepends a normalized hook clip **after** voiceover is merged.
  ///
  /// Video: `[hook][main]`. Audio: hook sound for the hook segment, then voiceover
  /// starting exactly when the main clip begins (no double delay).
  static Future<({String path, double hookOffsetSec})>
      prependHookVideoAfterAudioMerge({
    required String mergedVideoWithAudioPath,
    required String hookVideoPath,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Hook prepend is not available on web.');
    }
    final mainFile = File(mergedVideoWithAudioPath);
    final hookFile = File(hookVideoPath);
    if (!mainFile.existsSync()) {
      throw Exception('Merged video not found: $mergedVideoWithAudioPath');
    }
    if (!hookFile.existsSync()) {
      throw Exception('Hook video not found: $hookVideoPath');
    }

    final hookNormPath = await _normalizeHookClipWithAudio(hookFile.absolute.path);
    final hookMs = await probeMediaDurationMs(hookNormPath);
    if (hookMs == null || hookMs <= 0) {
      try {
        await File(hookNormPath).delete();
      } catch (_) {}
      throw Exception('Could not read hook video duration.');
    }
    final hookHasAudio = await _probeHasAudioStream(hookNormPath);

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_hook_prepend_${DateTime.now().millisecondsSinceEpoch}.mp4';
    final hookSec = hookMs / 1000.0;
    final hookSecStr = hookSec.toStringAsFixed(3);

    // Video: hook then main. Audio: hook sound for exactly hook video length,
    // then voiceover immediately (no adelay — concat already places voice after hook).
    final filterComplex = hookHasAudio
        ? '[0:v][1:v]concat=n=2:v=1:a=0[v];'
            '[0:a]aformat=sample_rates=44100:channel_layouts=stereo,'
            'aresample=async=1:first_pts=0,'
            'atrim=duration=$hookSecStr,apad=whole_dur=$hookSecStr[ha];'
            '[1:a]aformat=sample_rates=44100:channel_layouts=stereo,'
            'aresample=async=1:first_pts=0[va];'
            '[ha][va]concat=n=2:v=0:a=1[a]'
        : '[0:v][1:v]concat=n=2:v=1:a=0[v];'
            '[1:a]adelay=${hookMs}|${hookMs}[a]';

    final args = <String>[
      '-y',
      '-i',
      hookNormPath,
      '-i',
      mainFile.absolute.path,
      '-filter_complex',
      filterComplex,
      '-map',
      '[v]',
      '-map',
      '[a]',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-movflags',
      '+faststart',
      outPath,
    ];

    debugPrint(
      '[FFMPEG][prependHookVideoAfterAudioMerge] hookMs=$hookMs hookHasAudio=$hookHasAudio',
    );
    final session = await _execute(args).timeout(
      const Duration(seconds: 180),
      onTimeout: () {
        FFmpegKit.cancel();
        throw Exception('Hook prepend timed out');
      },
    );
    final returnCode = await session.getReturnCode();
    try {
      await File(hookNormPath).delete();
    } catch (_) {}
    if (!ReturnCode.isSuccess(returnCode)) {
      final outLog =
          await session.getAllLogsAsString() ?? await session.getOutput() ?? '';
      throw Exception(
        'Hook prepend failed: ${_cleanFfmpegError(outLog)}',
      );
    }
    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Hook prepend succeeded but output file is missing.');
    }
    return (path: out.absolute.path, hookOffsetSec: hookMs / 1000.0);
  }

  /// Normalizes hook to 1080×1920 portrait **keeping** its audio track.
  static Future<String> _normalizeHookClipWithAudio(String inputPath) async {
    final inFile = File(inputPath);
    if (!inFile.existsSync()) {
      throw Exception('Hook clip not found: $inputPath');
    }

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_hook_norm_${DateTime.now().millisecondsSinceEpoch}.mp4';

    final args = <String>[
      '-y',
      '-i',
      inFile.absolute.path,
      '-vf',
      'scale=1080:1920:force_original_aspect_ratio=decrease,'
          'pad=1080:1920:(ow-iw)/2:(oh-ih)/2:black,'
          'fps=30,format=yuv420p',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-movflags',
      '+faststart',
      outPath,
    ];

    debugPrint('[FFMPEG][normalizeHookWithAudio] ${args.join(' ')}');
    final session = await _execute(args);
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getAllLogsAsString() ?? await session.getOutput() ?? '';
      throw Exception(
        'Hook normalize failed: ${_compactFfmpegDetail(logs)}',
      );
    }
    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Hook normalize succeeded but output file is missing.');
    }
    return out.absolute.path;
  }

  /// When voiceover is longer than the merged clip video, appends a trimmed segment
  /// from [fillerAssetPath] so [mergeVideoWithAudio] does not crop trailing audio.
  ///
  /// Returns [videoPath] unchanged when audio is not longer or padding cannot be applied.
  /// Time-stretches [audioPath] so the voiceover spans the whole of [videoPath].
  ///
  /// The AI script never lands exactly on the plan duration: the model
  /// under-delivers words, and speaking rate varies by language and voice. Left
  /// alone, a short voiceover leaves dead silence at the end of the reel (the
  /// merge pads with `apad`) and a long one forces filler video onto the tail.
  ///
  /// `atempo` preserves pitch, so a small stretch is inaudible. The tempo is
  /// clamped to [minTempo]..[maxTempo] — beyond that speech starts to sound
  /// slurred or rushed, and any residue is left to the existing padding paths.
  ///
  /// Returns a new audio file, or [audioPath] unchanged when no fit is needed
  /// or anything fails — this must never block a render.
  static Future<String> fitAudioToVideoDuration({
    required String audioPath,
    required String videoPath,
    double minTempo = 0.85,
    double maxTempo = 1.15,
    int toleranceMs = 400,
  }) async {
    if (kIsWeb) return audioPath;

    try {
      final audioFile = File(audioPath);
      final videoFile = File(videoPath);
      if (!audioFile.existsSync() || !videoFile.existsSync()) return audioPath;

      final audioMs = await probeMediaDurationMs(audioFile.absolute.path);
      final videoMs = await probeMediaDurationMs(videoFile.absolute.path);
      if (audioMs == null || videoMs == null || audioMs <= 0 || videoMs <= 0) {
        debugPrint('[FFMPEG][fitAudio] duration probe failed; leaving audio as is');
        return audioPath;
      }

      final diffMs = (videoMs - audioMs).abs();
      if (diffMs <= toleranceMs) {
        debugPrint('[FFMPEG][fitAudio] within ${toleranceMs}ms — no stretch');
        return audioPath;
      }

      // atempo=t produces a track of duration audio/t, so t = audio / video.
      final rawTempo = audioMs / videoMs;
      final tempo = rawTempo.clamp(minTempo, maxTempo).toDouble();
      final projectedMs = audioMs / tempo;

      debugPrint(
        '[FFMPEG][fitAudio] audio=${(audioMs / 1000).toStringAsFixed(2)}s '
        'video=${(videoMs / 1000).toStringAsFixed(2)}s '
        'tempo=${tempo.toStringAsFixed(3)}'
        '${rawTempo != tempo ? " (clamped from ${rawTempo.toStringAsFixed(3)})" : ""} '
        '-> ${(projectedMs / 1000).toStringAsFixed(2)}s',
      );

      if ((tempo - 1.0).abs() < 0.005) return audioPath;

      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/reel_voice_fit_${DateTime.now().millisecondsSinceEpoch}.m4a';

      final args = <String>[
        '-y',
        '-i',
        audioFile.absolute.path,
        '-filter:a',
        'atempo=${tempo.toStringAsFixed(4)}',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        '-map_metadata',
        '-1',
        outPath,
      ];

      debugPrint('[FFMPEG][fitAudio] ${args.join(' ')}');
      final session = await _execute(args).timeout(
        const Duration(seconds: 120),
        onTimeout: () {
          debugPrint('[FFMPEG][fitAudio] timed out; keeping original audio');
          throw TimeoutException('atempo timed out');
        },
      );
      final rc = await session.getReturnCode();
      if (!ReturnCode.isSuccess(rc)) {
        final detail = await session.getAllLogsAsString() ?? '';
        debugPrint('[FFMPEG][fitAudio] failed: ${_compactFfmpegDetail(detail)}');
        return audioPath;
      }

      final out = File(outPath);
      if (!out.existsSync() || out.lengthSync() <= 0) return audioPath;

      final fittedMs = await probeMediaDurationMs(outPath);
      debugPrint(
        '[FFMPEG][fitAudio] done: ${((fittedMs ?? 0) / 1000).toStringAsFixed(2)}s',
      );
      return outPath;
    } catch (e) {
      debugPrint('[FFMPEG][fitAudio] error: $e — keeping original audio');
      return audioPath;
    }
  }

  static Future<String> padVideoWithFillerIfAudioLonger({
    required String videoPath,
    required String audioPath,
    String fillerAssetPath = assetFillerVideoPath,
  }) async {
    if (kIsWeb) return videoPath;

    final videoFile = File(videoPath);
    final audioFile = File(audioPath);
    if (!videoFile.existsSync() || !audioFile.existsSync()) {
      return videoPath;
    }

    final videoMs = await probeMediaDurationMs(videoFile.absolute.path);
    final audioMs = await probeMediaDurationMs(audioFile.absolute.path);
    if (videoMs == null || audioMs == null) {
      debugPrint(
        '[FFMPEG][padVideoWithFiller] duration probe failed; skipping filler pad',
      );
      return videoPath;
    }

    const toleranceMs = 300;
    if (audioMs <= videoMs + toleranceMs) {
      return videoPath;
    }

    final gapSec = (audioMs - videoMs) / 1000.0;
    if (gapSec <= 0.05) return videoPath;

    final fillerTempPath = await _copyBundledAssetVideoToTemp(fillerAssetPath);
    final fillerMs = await probeMediaDurationMs(fillerTempPath);
    if (fillerMs == null || fillerMs <= 0) {
      debugPrint(
        '[FFMPEG][padVideoWithFiller] filler duration unknown; skipping pad',
      );
      return videoPath;
    }

    final fillerTakeSec = math.min(gapSec, fillerMs / 1000.0);
    if (fillerTakeSec <= 0.05) return videoPath;
    if (gapSec > fillerMs / 1000.0) {
      debugPrint(
        '[FFMPEG][padVideoWithFiller] gap=${gapSec.toStringAsFixed(2)}s '
        'exceeds filler=${(fillerMs / 1000.0).toStringAsFixed(2)}s; '
        'padding with available filler only',
      );
    }

    debugPrint(
      '[FFMPEG][padVideoWithFiller] video=${(videoMs / 1000.0).toStringAsFixed(2)}s '
      'audio=${(audioMs / 1000.0).toStringAsFixed(2)}s '
      'filler=${fillerTakeSec.toStringAsFixed(2)}s',
    );

    final fillerSegmentPath = await _trimNormalizeVerticalClip(
      inputPath: fillerTempPath,
      maxDurationSec: fillerTakeSec,
    );

    // Main video is already 1080x1920 from the upload merge; filler segment is too.
    // Append with stream copy (one pass) instead of re-normalizing both clips again.
    return _appendPreNormalizedVerticalClips(<String>[
      videoFile.absolute.path,
      fillerSegmentPath,
    ]);
  }

  /// Joins clips that are already 1080x1920 H.264. Tries stream copy first, then
  /// a single re-encode concat if copy is rejected by the device FFmpeg build.
  static Future<String> _appendPreNormalizedVerticalClips(
    List<String> videoPaths,
  ) async {
    if (videoPaths.isEmpty) {
      throw Exception('No clips to append.');
    }
    if (videoPaths.length == 1) return videoPaths.first;

    for (final p in videoPaths) {
      if (!File(p).existsSync()) {
        throw Exception('Clip not found: $p');
      }
    }

    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final outPath = '${dir.path}/reel_append_$ts.mp4';
    final listPath = '${dir.path}/reel_append_list_$ts.txt';
    final listBody = videoPaths
        .map((p) => "file '${p.replaceAll("'", "'\\''")}'")
        .join('\n');
    await File(listPath).writeAsString(listBody);

    final copyArgs = <String>[
      '-y',
      '-fflags',
      '+genpts',
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      listPath,
      '-an',
      '-c',
      'copy',
      '-movflags',
      '+faststart',
      outPath,
    ];
    debugPrint('[FFMPEG][appendPreNormalized] copy ${copyArgs.join(' ')}');
    final copySession = await _execute(copyArgs);
    final copyCode = await copySession.getReturnCode();
    try {
      await File(listPath).delete();
    } catch (_) {}
    if (ReturnCode.isSuccess(copyCode) && File(outPath).existsSync()) {
      debugPrint('[FFMPEG][appendPreNormalized] stream copy OK');
      return outPath;
    }

    final copyLogs =
        await copySession.getAllLogsAsString() ??
        await copySession.getOutput() ??
        '';
    debugPrint(
      '[FFMPEG][appendPreNormalized] copy failed, re-encode concat: '
      '${_compactFfmpegDetail(copyLogs)}',
    );

    final inputs = <String>[];
    for (final p in videoPaths) {
      inputs.addAll(['-i', p]);
    }
    final n = videoPaths.length;
    final filterInputs = List<String>.generate(n, (i) => '[$i:v]').join();
    final encodeOutPath = '${dir.path}/reel_append_enc_$ts.mp4';
    final encodeArgs = <String>[
      '-y',
      ...inputs,
      '-filter_complex',
      '${filterInputs}concat=n=$n:v=1:a=0[v]',
      '-map',
      '[v]',
      '-an',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      encodeOutPath,
    ];
    debugPrint('[FFMPEG][appendPreNormalized] encode ${encodeArgs.join(' ')}');
    final encodeSession = await _execute(encodeArgs);
    final encodeCode = await encodeSession.getReturnCode();
    if (!ReturnCode.isSuccess(encodeCode)) {
      final logs =
          await encodeSession.getAllLogsAsString() ??
          await encodeSession.getOutput() ??
          '';
      throw Exception(
        'Append filler failed: ${_compactFfmpegDetail(logs)}',
      );
    }
    final encoded = File(encodeOutPath);
    if (!encoded.existsSync()) {
      throw Exception('Append filler succeeded but output file is missing.');
    }
    return encoded.absolute.path;
  }

  static Future<String> _copyBundledAssetVideoToTemp(String assetPath) async {
    final data = await rootBundle.load(assetPath);
    final dir = await getTemporaryDirectory();
    final safe = assetPath.split('/').last;
    final outPath =
        '${dir.path}/asset_vid_${DateTime.now().millisecondsSinceEpoch}_$safe';
    final out = File(outPath);
    await out.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return out.absolute.path;
  }

  static Future<String> _trimNormalizeVerticalClip({
    required String inputPath,
    required double maxDurationSec,
  }) async {
    final inFile = File(inputPath);
    if (!inFile.existsSync()) {
      throw Exception('Clip not found: $inputPath');
    }

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/reel_trim_norm_${DateTime.now().millisecondsSinceEpoch}.mp4';

    final args = <String>[
      '-y',
      '-i',
      inFile.absolute.path,
      '-t',
      maxDurationSec.toStringAsFixed(3),
      '-an',
      '-vf',
      'scale=1080:1920:force_original_aspect_ratio=decrease,'
          'pad=1080:1920:(ow-iw)/2:(oh-ih)/2:black,'
          'fps=30,format=yuv420p',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-movflags',
      '+faststart',
      outPath,
    ];

    debugPrint('[FFMPEG][trimNormalizeVerticalClip] ${args.join(' ')}');
    final session = await _execute(args);
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getAllLogsAsString() ?? await session.getOutput() ?? '';
      throw Exception(
        'Filler trim failed: ${_compactFfmpegDetail(logs)}',
      );
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Filler trim succeeded but output file is missing.');
    }
    return out.absolute.path;
  }

  /// Normalizes each input video to a vertical 1080x1920 H.264 MP4 (video-only)
  /// by scaling to fit and padding with black bars, then concatenates them in order.
  ///
  /// This is the most reliable approach when inputs have mixed resolution/fps/orientation.
  static Future<String> normalizeAndConcatToVertical1080x1920(
    List<String> videoPaths,
  ) async {
    if (kIsWeb) {
      throw UnsupportedError('Video concatenation is not available on web.');
    }
    if (videoPaths.isEmpty) {
      throw Exception('No videos selected for concatenation.');
    }

    final inputFiles = <File>[];
    for (final p in videoPaths) {
      final f = File(p);
      if (!f.existsSync()) {
        throw Exception('Video file not found: $p');
      }
      inputFiles.add(f);
    }

    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final normalizedPaths = <String>[];

    // 1) Normalize each clip to the same format (1080x1920 portrait, 30fps, yuv420p).
    for (var i = 0; i < inputFiles.length; i++) {
      final inFile = inputFiles[i];
      final outPath = '${dir.path}/reel_norm_${ts}_$i.mp4';

      final args = <String>[
        '-y',
        '-i',
        inFile.absolute.path,
        // Video only; we add voiceover later.
        '-an',
        // Fit inside 1080x1920, preserve aspect ratio, pad remaining area with black.
        // Landscape clips end up with black bars top/bottom (as requested).
        '-vf',
        'scale=1080:1920:force_original_aspect_ratio=decrease,'
            'pad=1080:1920:(ow-iw)/2:(oh-ih)/2:black,'
            'fps=30,format=yuv420p',
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '23',
        '-movflags',
        '+faststart',
        outPath,
      ];

      debugPrint(
        '[FFMPEG][normalize clip ${i + 1}] command: ${args.join(' ')}',
      );
      final session = await _execute(args);
      final returnCode = await session.getReturnCode();
      debugPrint(
        '[FFMPEG][normalize clip ${i + 1}] returnCode=${returnCode?.getValue()} success=${ReturnCode.isSuccess(returnCode)}',
      );
      if (!ReturnCode.isSuccess(returnCode)) {
        final logs = await session.getOutput();
        final fallback = await session.getAllLogsAsString() ?? '';
        final detail = (logs != null && logs.isNotEmpty)
            ? logs
            : (fallback.isNotEmpty
                  ? fallback
                  : 'code=${returnCode?.getValue()}');
        debugPrint('[FFMPEG][normalize clip ${i + 1}] FAILED output:\n$detail');
        throw Exception(
          'Normalize failed (clip ${i + 1}): ${_compactFfmpegDetail(detail)}',
        );
      }

      final out = File(outPath);
      if (!out.existsSync()) {
        throw Exception(
          'Normalize reported success but output file is missing.',
        );
      }
      normalizedPaths.add(out.absolute.path);
    }

    // 2) Concat normalized clips with re-encode for duration safety.
    // Using stream copy here can occasionally trim tail frames on some devices.
    final listPath = '${dir.path}/reel_concat_norm_list_$ts.txt';
    final outPath = '${dir.path}/reel_concat_vertical_$ts.mp4';
    final listFile = File(listPath);
    final listBody = normalizedPaths
        .map((p) => "file '${p.replaceAll("'", "'\\''")}'")
        .join('\n');
    await listFile.writeAsString(listBody);

    final concatArgs = <String>[
      '-y',
      '-fflags',
      '+genpts',
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      listFile.absolute.path,
      '-an',
      '-vf',
      'fps=30,format=yuv420p',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '23',
      '-movflags',
      '+faststart',
      outPath,
    ];

    debugPrint('[FFMPEG][concat normalized] command: ${concatArgs.join(' ')}');
    final concatSession = await _execute(concatArgs);
    final concatCode = await concatSession.getReturnCode();
    debugPrint(
      '[FFMPEG][concat normalized] returnCode=${concatCode?.getValue()} success=${ReturnCode.isSuccess(concatCode)}',
    );
    try {
      await listFile.delete();
    } catch (_) {}
    if (!ReturnCode.isSuccess(concatCode)) {
      final logs = await concatSession.getOutput();
      final fallback = await concatSession.getAllLogsAsString() ?? '';
      final detail = (logs != null && logs.isNotEmpty)
          ? logs
          : (fallback.isNotEmpty ? fallback : 'code=${concatCode?.getValue()}');
      debugPrint('[FFMPEG][concat normalized] FAILED output:\n$detail');
      throw Exception('Concat failed: ${_compactFfmpegDetail(detail)}');
    }

    final out = File(outPath);
    if (!out.existsSync()) {
      throw Exception('Concat reported success but output file is missing.');
    }
    return out.absolute.path;
  }
}
