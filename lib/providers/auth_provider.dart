import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/api_client.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/iap_service.dart';

const String _keyUserJson = 'user_json';

/// User state — login pachhi setUser() thi user set + local save. Restart par loadFromStorage() thi restore.
class AuthProvider extends ChangeNotifier {
  UserModel? _user;
  bool _isLoggedIn = false;
  bool _isRestored = false;

  UserModel? get user => _user;
  String? get userName => _user?.fullName;
  String? get phone => _user?.mobileNo;
  bool get isLoggedIn => _isLoggedIn;
  bool get isRestored => _isRestored;

  /// Restore user from local storage (call once on app start).
  Future<void> loadFromStorage() async {
    if (_isRestored) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_keyUserJson);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final map = jsonDecode(jsonStr) as Map<String, dynamic>;
        _user = UserModel.fromJson(map);
        _isLoggedIn = true;
        ApiClient.setAuthToken(_user?.authToken);
        // A session exists, so App Store transactions can now be credited to
        // an account — including any left unfinished by an earlier launch.
        IapService.instance.start();
      }
    } catch (_) {
      _user = null;
      _isLoggedIn = false;
    }
    _isRestored = true;
    notifyListeners();
  }

  void setUser(UserModel? user) {
    if (user == null) {
      _user = null;
      _isLoggedIn = false;
      ApiClient.setAuthToken(null);
      _persistUser(null);
      notifyListeners();
      return;
    }

    final merged = _mergeAuthToken(user);
    ApiClient.setAuthToken(merged.authToken);
    IapService.instance.start();
    _user = merged;
    _isLoggedIn = true;
    _persistUser(merged);
    notifyListeners();
  }

  /// Profile/update responses often omit `token` — keep existing JWT for same user.
  UserModel _mergeAuthToken(UserModel incoming) {
    final t = incoming.authToken?.trim();
    if (t != null && t.isNotEmpty) return incoming;
    if (_user != null && _user!.id == incoming.id) {
      final k = _user!.authToken?.trim();
      if (k != null && k.isNotEmpty) return incoming.copyWith(authToken: k);
    }
    return incoming;
  }

  Future<void> _persistUser(UserModel? user) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (user != null) {
        await prefs.setString(_keyUserJson, jsonEncode(user.toJson()));
      } else {
        await prefs.remove(_keyUserJson);
      }
    } catch (_) {}
  }

  Future<void> logout() async {
    final uid = _user?.id ?? '';
    if (uid.isNotEmpty) {
      try {
        await ApiService.logout(uid);
      } catch (_) {}
    }
    _user = null;
    _isLoggedIn = false;
    ApiClient.setAuthToken(null);
    await _persistUser(null);
    notifyListeners();
  }

  /// Login via API — on success sets user and persists.
  Future<({bool success, String message})> login({
    required String mobileNo,
    required String password,
    String fcmToken = '',
  }) async {
    final result = await ApiService.login(
      mobileNo: mobileNo,
      password: password,
      fcmToken: fcmToken,
    );
    if (result.success && result.user != null) {
      setUser(result.user);
      return (success: true, message: result.message);
    }
    if (result.success && result.user == null) {
      return (
        success: false,
        message: result.message.isNotEmpty ? result.message : 'Could not read account data.',
      );
    }
    return (success: false, message: result.message);
  }

  /// Register via API.
  Future<({bool success, String message})> register({
    required String fullName,
    required String mobileNo,
    required String password,
    required String userType, // business | individual
    required String state,
    required String city,
    String businessName = '',
    String fcmToken = '',
    String? idToken,
  }) async {
    return ApiService.register(
      fullName: fullName,
      mobileNo: mobileNo,
      password: password,
      userType: userType,
      businessName: businessName,
      state: state,
      city: city,
      fcmToken: fcmToken,
      idToken: idToken,
    );
  }

  /// Change password via API.
  Future<({bool success, String message})> changePassword({
    required String userId,
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    return ApiService.changePassword(
      userId: userId,
      oldPassword: oldPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
  }

  /// Forgot password: send OTP to mobile number.
  Future<({bool success, String message})> sendForgotPasswordOtp(String mobileNo) async {
    final result = await ApiService.sendForgotPasswordOtp(mobileNo);
    return (success: result.success, message: result.message);
  }

  /// Forgot password: verify OTP for mobile number.
  Future<({bool success, String message})> verifyForgotPasswordOtp({
    required String mobileNo,
    required String otp,
    String? idToken,
  }) async {
    return ApiService.verifyForgotPasswordOtp(
      mobileNo: mobileNo,
      otp: otp,
      idToken: idToken,
    );
  }

  /// Forgot password: reset password using mobile number and new password.
  Future<({bool success, String message})> resetForgotPassword({
    required String mobileNo,
    required String newPassword,
    String? idToken,
  }) async {
    return ApiService.resetForgotPassword(
      mobileNo: mobileNo,
      newPassword: newPassword,
      idToken: idToken,
    );
  }

  /// Delete account via API. On success, logs out and clears local user.
  Future<({bool success, String message})> deleteAccount() async {
    final userId = _user?.id ?? '';
    if (userId.isEmpty) return (success: false, message: 'Not logged in');
    final result = await ApiService.deleteAccount();
    if (result.success) {
      await logout();
    }
    return result;
  }
}
