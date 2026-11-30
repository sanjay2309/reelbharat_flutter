/// Sarvam AI voice options for reel voiceovers. Speech itself comes from our
/// backend (`POST /reel/generate-voice`), which holds the Sarvam key — the app
/// ships none.
class SarvamConstants {
  SarvamConstants._();

  static const List<String> femaleVoices = [
    'Simran', 'Suhani',
  ];

  static const List<String> maleVoices = [
    'Shubh', 'Sumit', 'Rahul', 'Ratan',
  ];

  /// Maps reel language name → Sarvam `target_language_code`.
  static String languageCodeFor(String reelLanguage) {
    switch (reelLanguage.toLowerCase().trim()) {
      case 'hindi':
        return 'hi-IN';
      case 'gujarati':
        return 'gu-IN';
      case 'marathi':
        return 'mr-IN';
      case 'english':
      default:
        return 'en-IN';
    }
  }

  /// Default speaker for a given gender (first in the list).
  static String defaultSpeakerFor(String voiceGender) {
    return voiceGender.toLowerCase().trim() == 'male'
        ? maleVoices.first
        : femaleVoices.first;
  }
}
