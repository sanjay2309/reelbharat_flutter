/// City from get-cities API (supports `city_name` or `name`)
class CityModel {
  const CityModel({
    required this.id,
    required this.stateId,
    required this.cityName,
  });

  final String id;
  final String stateId;
  final String cityName;

  factory CityModel.fromJson(Map<String, dynamic> json) {
    String asString(dynamic v) => (v ?? '').toString();
    final nestedState = json['state'];
    String nestedStateId = '';
    if (nestedState is Map) {
      nestedStateId = asString(nestedState['id']).trim();
    }
    final rawStateId = asString(json['state_id']).trim();
    final sid = rawStateId.isNotEmpty ? rawStateId : nestedStateId;
    final rawName = asString(json['city_name']).trim().isNotEmpty ? asString(json['city_name']) : asString(json['name']);
    final name = rawName.toString().trim();
    return CityModel(
      id: (json['id'] ?? '').toString(),
      stateId: sid,
      cityName: name,
    );
  }
}
