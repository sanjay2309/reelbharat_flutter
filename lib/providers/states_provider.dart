import 'package:flutter/foundation.dart';

import '../models/city_model.dart';
import '../models/state_model.dart';
import '../services/api_service.dart';

/// States from get-states, cities from get-cities — edit profile (and any screen needing state/city).
class StatesProvider extends ChangeNotifier {
  List<StateModel> _states = [];
  List<CityModel> _cities = [];
  bool _loadingStates = false;
  bool _loadingCities = false;
  String? _lastStateId;

  List<StateModel> get states => List.unmodifiable(_states);
  List<CityModel> get cities => List.unmodifiable(_cities);
  bool get loadingStates => _loadingStates;
  bool get loadingCities => _loadingCities;

  Future<void> loadStates([String userId = '']) async {
    _loadingStates = true;
    notifyListeners();
    try {
      _states = await ApiService.getStates(userId);
      _lastStateId = null;
      _cities = [];
    } catch (_) {
      _states = [];
    } finally {
      _loadingStates = false;
      notifyListeners();
    }
  }

  Future<void> loadCities(String stateId) async {
    if (stateId.isEmpty) return;
    if (_lastStateId == stateId && _cities.isNotEmpty) return;
    _loadingCities = true;
    _lastStateId = stateId;
    notifyListeners();
    try {
      _cities = await ApiService.getCities(stateId);
    } catch (_) {
      _cities = [];
    } finally {
      _loadingCities = false;
      notifyListeners();
    }
  }

  void clearCities() {
    _cities = [];
    _lastStateId = null;
    notifyListeners();
  }

  void clear() {
    _states = [];
    _cities = [];
    _lastStateId = null;
    notifyListeners();
  }
}
