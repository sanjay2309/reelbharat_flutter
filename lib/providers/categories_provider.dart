import 'package:flutter/foundation.dart';

import '../models/category_model.dart';
import '../services/api_service.dart';

/// Categories from get-categories API — home slider & create reel mate
class CategoriesProvider extends ChangeNotifier {
  List<CategoryModel> _categories = [];
  bool _loading = false;
  bool _loaded = false;

  List<CategoryModel> get categories => List.unmodifiable(_categories);
  bool get loading => _loading;
  bool get loaded => _loaded;

  Future<void> loadCategories() async {
    if (_loading || _loaded) return;
    _loading = true;
    notifyListeners();
    try {
      _categories = await ApiService.getCategories();
      _loaded = true;
    } catch (_) {
      _categories = [];
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
