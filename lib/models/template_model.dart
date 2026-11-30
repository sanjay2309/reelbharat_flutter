/// Template from get-templates API
class TemplateModel {
  const TemplateModel({
    required this.id,
    required this.templateName,
    this.isVariation,
    this.categoryId,
    this.status,
    this.templateScript,
    this.previewAudio,
  });

  final String id;
  final String templateName;
  final String? isVariation;
  final String? categoryId;
  final String? status;
  final String? templateScript;
  final String? previewAudio;

  factory TemplateModel.fromJson(Map<String, dynamic> json) {
    String? str(dynamic v) {
      final s = v?.toString();
      return (s != null && s.isNotEmpty) ? s : null;
    }
    return TemplateModel(
      id: (json['id'] ?? '').toString(),
      templateName: (json['template_name'] ?? '').toString(),
      isVariation: str(json['is_variation']),
      categoryId: str(json['category_id']),
      status: str(json['status']),
      templateScript: str(json['template_script']),
      previewAudio: str(json['preview_audio']),
    );
  }
}
