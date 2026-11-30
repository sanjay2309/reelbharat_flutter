/// Language from GET `/category/get-languages`
class LanguageModel {
  const LanguageModel({
    required this.id,
    required this.languageCode,
    required this.languageName,
  });

  final String id;
  final String languageCode;
  final String languageName;

  factory LanguageModel.fromJson(Map<String, dynamic> json) {
    return LanguageModel(
      id: (json['id'] ?? '').toString(),
      languageCode: (json['language_code'] ?? json['code'] ?? '').toString(),
      languageName: (json['language_name'] ?? json['name'] ?? '').toString(),
    );
  }
}

