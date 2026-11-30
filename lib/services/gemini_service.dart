import 'dart:convert';

import '../core/api/api_client.dart';

/// Gets a spoken reel script from our backend (`POST /reel/generate-script`).
///
/// The backend holds the Gemini key and builds the prompt; the app never
/// talks to Google directly and ships no AI key. Script length is calibrated
/// on the server to [reelDurationSeconds].
class GeminiService {
  GeminiService._();

  /// Returns the script string, or throws.
  static Future<String> generateReelScript({
    required String categoryName,
    required String name,
    required String address,
    required String details,
    required int reelDurationSeconds,
    required String voiceGender, // male | female
    required String scriptLanguage, // Hindi | English | Gujarati | Marathi
    /// Keys are API `field_label`, values are user input (for script context).
    Map<String, String> categoryFieldValues = const {},
  }) async {
    final res = await ApiClient.post('/reel/generate-script', {
      'category_name': categoryName,
      'name': name,
      'address': address,
      'details': details,
      'reel_duration_seconds': reelDurationSeconds,
      'voice_gender': voiceGender,
      'script_language': scriptLanguage,
      'category_field_values': categoryFieldValues,
    });

    Map<String, dynamic>? map;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) map = decoded;
    } catch (_) {}

    final ok = map != null && (map['status'] == true || map['success'] == true);
    final data = map?['data'];
    final script = data is Map ? (data['script'] ?? '').toString().trim() : '';
    // A server without Marathi answers 400; Hindi is also Devanagari and the
    // closest it can write until it is updated.
    if (!ok && res.statusCode == 400 && scriptLanguage == 'Marathi') {
      return generateReelScript(
        categoryName: categoryName,
        name: name,
        address: address,
        details: details,
        reelDurationSeconds: reelDurationSeconds,
        voiceGender: voiceGender,
        scriptLanguage: 'Hindi',
        categoryFieldValues: categoryFieldValues,
      );
    }
    if (!ok || script.isEmpty) {
      throw Exception(
        'Script request failed (HTTP ${res.statusCode}): ${map?['message'] ?? ''}',
      );
    }
    return script;
  }
}
