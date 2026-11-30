import 'package:flutter/foundation.dart';

import '../models/onboarding_item.dart';
import '../services/api_service.dart';

/// Onboarding items. Load via ApiService.
class OnboardingProvider extends ChangeNotifier {
  List<OnboardingItem> _list = [];
  bool _loading = false;
  bool _loaded = false;

  List<OnboardingItem> get items => List.unmodifiable(_list);
  bool get loading => _loading;
  bool get loaded => _loaded;

  Future<void> load() async {
    if (_loaded) return;
    _loading = true;
    notifyListeners();
    try {
      _list = await ApiService.getOnboarding();
      _loaded = true;
    } catch (_) {
      _list = [];
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void clear() {
    _list = [];
    _loaded = false;
    notifyListeners();
  }
}
