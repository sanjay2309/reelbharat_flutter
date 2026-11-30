import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/user_model.dart';
import '../services/api_service.dart';

/// Profile + listing/saved counts. All via ApiService.
class ProfileProvider extends ChangeNotifier {
  UserModel? _profile;
  bool _loading = false;
  int _savedCount = 0;
  int _listingCount = 0;
  int _viewsCount = 0;

  UserModel? get profile => _profile;
  bool get loading => _loading;
  int get savedCount => _savedCount;
  int get listingCount => _listingCount;
  int get viewsCount => _viewsCount;

  /// Load profile and counts for user.
  Future<void> loadProfile(String userId) async {
    if (userId.isEmpty) return;
    _loading = true;
    notifyListeners();
    try {
      final result = await ApiService.getProfile(userId);
      _profile = result.user;
      final savedList = await ApiService.getSavedListings(userId);
      final listingList = await ApiService.getMyListings(userId);
      // Counts from list endpoints — getProfile `saved_count` / `listing_count` are often stale
      // until the next cold start; prefer live lists so Home save → Profile updates immediately.
      _listingCount = listingList.length;
      _savedCount = savedList.length;
      final fromProfile = _profile?.totalViews ?? 0;
      final fromListings = listingList.fold<int>(0, (sum, r) {
        return sum + (int.tryParse((r.totalView ?? '').trim()) ?? 0);
      });
      _viewsCount = fromProfile > 0 ? fromProfile : fromListings;
    } catch (_) {
      _profile = null;
      _savedCount = 0;
      _listingCount = 0;
      _viewsCount = 0;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Update profile via API. On success updates local profile.
  Future<({bool success, String message, UserModel? user})> updateProfile({
    required String userId,
    required String fullName,
    required String mobileNo,
    String email = '',
    String dob = '',
    String gender = '',
    String state = '',
    String city = '',
    String userType = '',
    String businessName = '',
    File? profilePhoto,
  }) async {
    final result = await ApiService.updateProfile(
      userId: userId,
      fullName: fullName,
      mobileNo: mobileNo,
      email: email,
      dob: dob,
      gender: gender,
      state: state,
      city: city,
      userType: userType,
      businessName: businessName,
      profilePhoto: profilePhoto,
    );
    if (result.success && result.user != null) {
      _profile = result.user;
      notifyListeners();
    }
    return (
      success: result.success,
      message: result.message,
      user: result.user,
    );
  }

  void clear() {
    _profile = null;
    _savedCount = 0;
    _listingCount = 0;
    _viewsCount = 0;
    notifyListeners();
  }
}
