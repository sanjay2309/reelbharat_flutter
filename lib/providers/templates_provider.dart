import 'package:flutter/foundation.dart';

import '../models/template_model.dart';
import '../services/api_service.dart';

/// Templates from get-templates API — create reel Select Template step (per category_id)
class TemplatesProvider extends ChangeNotifier {
  List<TemplateModel> _templates = [];
  bool _loading = false;
  String? _lastLoadedCategoryId;

  List<TemplateModel> get templates => List.unmodifiable(_templates);
  bool get loading => _loading;

  Future<void> loadTemplates(String categoryId) async {
    if (categoryId.isEmpty) return;
    if (_loading) return;
    if (_lastLoadedCategoryId == categoryId && _templates.isNotEmpty) return;
    _loading = true;
    notifyListeners();
    try {
      _templates = await ApiService.getTemplates(categoryId);
      _lastLoadedCategoryId = categoryId;
    } catch (_) {
      _templates = [];
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
