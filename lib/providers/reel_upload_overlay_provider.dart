import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

enum ReelUploadStatus { idle, uploading, success, failed }

/// Global upload overlay state with dummy progress.
class ReelUploadOverlayProvider extends ChangeNotifier {
  ReelUploadStatus status = ReelUploadStatus.idle;
  int progress = 0; // 0..100
  String message = '';

  Timer? _timer;

  bool get visible => status != ReelUploadStatus.idle;

  void start({String message = 'Uploading reel…'}) {
    _timer?.cancel();
    status = ReelUploadStatus.uploading;
    progress = 1;
    this.message = message;
    notifyListeners();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (status != ReelUploadStatus.uploading) return;
      if (progress >= 99) return;
      // Dummy progress: slow +1/sec, cap at 99 until actual completion.
      progress = (progress + 1).clamp(1, 99);
      notifyListeners();
    });
  }

  Future<void> succeed({String message = 'Upload done'}) async {
    _timer?.cancel();
    status = ReelUploadStatus.success;
    this.message = message;
    // Jump to 100 quickly.
    if (progress < 100) {
      progress = 100;
    }
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 900));
    reset();
  }

  Future<void> fail({String message = 'Upload failed'}) async {
    _timer?.cancel();
    status = ReelUploadStatus.failed;
    this.message = message;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    reset();
  }

  void reset() {
    _timer?.cancel();
    _timer = null;
    status = ReelUploadStatus.idle;
    progress = 0;
    message = '';
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class ReelUploadOverlayBanner extends StatelessWidget {
  const ReelUploadOverlayBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final status = context.select((ReelUploadOverlayProvider p) => p.status);
    final visible = context.select((ReelUploadOverlayProvider p) => p.visible);
    if (!visible) return const SizedBox.shrink();

    return IgnorePointer(
      ignoring: true,
      child: SafeArea(
        child: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 12, top: 10),
            child: _BannerBody(key: ValueKey<String>(status.name)),
          ),
        ),
      ),
    );
  }
}

class _BannerBody extends StatelessWidget {
  const _BannerBody({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ReelUploadOverlayProvider>();
    final Color bg;
    final IconData icon;
    switch (p.status) {
      case ReelUploadStatus.uploading:
        bg = const Color(0xFF111827);
        icon = Icons.cloud_upload_rounded;
        break;
      case ReelUploadStatus.success:
        bg = const Color(0xFF065F46);
        icon = Icons.check_circle_rounded;
        break;
      case ReelUploadStatus.failed:
        bg = const Color(0xFF7F1D1D);
        icon = Icons.error_rounded;
        break;
      case ReelUploadStatus.idle:
        return const SizedBox.shrink();
    }

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 190,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(color: Colors.black26, blurRadius: 14, offset: Offset(0, 8)),
          ],
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    strokeWidth: 3,
                    value: (p.progress.clamp(0, 100)) / 100.0,
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                    valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                  Icon(icon, size: 14, color: Colors.white),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                p.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${p.progress}%',
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}

