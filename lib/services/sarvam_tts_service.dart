import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/api/api_client.dart';

/// Reel voiceover from our backend (`POST /reel/generate-voice`) → temp MP3.
///
/// The backend holds the Sarvam AI key and calls Sarvam text-to-speech; the
/// app never talks to Sarvam directly and ships no AI key.
class SarvamTtsService {
  SarvamTtsService._();

  /// Synthesizes [text] and returns the path to a temp `.mp3` file.
  ///
  /// Throws an [Exception] carrying the backend's `message` when it sends one.
  static Future<String> synthesize({
    required String text,
    required String languageCode,
    required String speaker,
    double pace = 1.0,
  }) async {
    final res = await ApiClient.post('/reel/generate-voice', {
      'text': text,
      'language_code': languageCode,
      'speaker': speaker.toLowerCase(),
      'pace': pace,
    });

    final contentType = (res.headers['content-type'] ?? '').toLowerCase();
    if (res.statusCode == 200 &&
        contentType.startsWith('audio/') &&
        res.bodyBytes.isNotEmpty) {
      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/sarvam_tts_${DateTime.now().millisecondsSinceEpoch}.mp3';
      await File(outPath).writeAsBytes(res.bodyBytes, flush: true);
      return outPath;
    }

    // A server without the Marathi voice answers 400; fall back to Hindi,
    // which reads Devanagari, until it is updated.
    if (res.statusCode == 400 && languageCode == 'mr-IN') {
      return synthesize(
        text: text,
        languageCode: 'hi-IN',
        speaker: speaker,
        pace: pace,
      );
    }

    var message = '';
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        message = (decoded['message'] ?? '').toString().trim();
      }
    } catch (_) {}
    // Prefer the backend's reason (per-user vs daily limit read differently).
    if (message.isEmpty && res.statusCode == 429) {
      message = 'Too many voice requests — please try again later.';
    }
    throw Exception(
      message.isNotEmpty
          ? message
          : 'Voice request failed (HTTP ${res.statusCode}).',
    );
  }
}
