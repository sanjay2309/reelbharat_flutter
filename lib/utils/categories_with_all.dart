import '../models/category_model.dart';

/// Synthetic **All** row: blank `id` so callers omit `category_id` in API requests.
const CategoryModel kCategoriesAllOption = CategoryModel(
  id: '',
  categoryName: 'All',
);

/// Prepends [kCategoriesAllOption] without mutating the provider list; drops API
/// rows named `All` so the chip/slider does not duplicate.
List<CategoryModel> categoriesWithAllFirst(List<CategoryModel> api) {
  final rest = <CategoryModel>[];
  final seen = <String>{};
  var hadAllFromApi = false;
  for (final c in api) {
    final name = c.categoryName.trim();
    if (name.isEmpty) continue;
    if (name == 'All') {
      hadAllFromApi = true;
      continue;
    }
    if (seen.contains(name)) continue;
    seen.add(name);
    rest.add(c);
  }
  if (!hadAllFromApi && rest.isEmpty) return const [kCategoriesAllOption];
  return [kCategoriesAllOption, ...rest];
}
