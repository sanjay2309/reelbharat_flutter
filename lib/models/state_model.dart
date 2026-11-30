/// State from get-states API (supports `state_name` or `name`)
class StateModel {
  const StateModel({required this.id, required this.stateName, this.code});

  final String id;
  final String stateName;
  final String? code;

  factory StateModel.fromJson(Map<String, dynamic> json) {
    final rawName = (json['state_name'] ?? json['name'] ?? '').toString();
    final name = rawName.trim();
    final c = (json['code'] ?? '').toString().trim();
    return StateModel(
      id: (json['id'] ?? '').toString(),
      stateName: name,
      code: c.isEmpty ? null : c,
    );
  }
}
