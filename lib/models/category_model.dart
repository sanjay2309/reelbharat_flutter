import '../core/api/api_constants.dart';

/// Category from get-categories API
class CategoryModel {
  const CategoryModel({
    required this.id,
    required this.categoryName,
    this.categoryIcon = '',
    this.status,
  });

  final String id;
  final String categoryName;
  /// Raw value from API (`category_icon`) — URL or relative path.
  final String categoryIcon;
  final String? status;

  /// Full URL for network image when `category_icon` is set.
  String get resolvedCategoryIconUrl {
    final raw = categoryIcon.trim();
    if (raw.isEmpty) return '';
    final lower = raw.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) return raw;
    return ApiConstants.profilePhotoUrl(raw);
  }

  factory CategoryModel.fromJson(Map<String, dynamic> json) {
    final s = json['status']?.toString();
    return CategoryModel(
      id: (json['id'] ?? '').toString(),
      categoryName: (json['category_name'] ?? '').toString(),
      categoryIcon: (json['category_icon'] ?? '').toString(),
      status: (s != null && s.isNotEmpty) ? s : null,
    );
  }
}
