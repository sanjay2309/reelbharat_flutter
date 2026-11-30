import 'dart:ui' show Size;

import 'package:video_player/video_player.dart';

/// After [VideoPlayerController.initialize], Android release builds sometimes keep
/// [VideoPlayerValue.size] at zero briefly; layout with 0×0 breaks [VideoPlayer] / [FittedBox].
Future<void> waitForNonZeroVideoSize(
  VideoPlayerController c, {
  Duration step = const Duration(milliseconds: 40),
  int maxSteps = 15,
}) async {
  for (var i = 0; i < maxSteps; i++) {
    final s = c.value.size;
    if (s.width > 0 && s.height > 0) return;
    await Future<void>.delayed(step);
  }
}

/// Fallback portrait layout when size is still unknown (short-form reels).
Size videoLayoutSizeOrPortraitFallback(VideoPlayerValue v) {
  final s = v.size;
  if (s.width > 0 && s.height > 0) return s;
  return const Size(9, 16);
}
