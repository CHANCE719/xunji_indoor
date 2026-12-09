import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/user.dart';
import 'services/api_service.dart';

class UserManager extends ChangeNotifier {
  User? _currentUser;
  bool _isLoggedIn = false;
  bool _isLoading = false;
  String? _lastError;
  static const String _userKey = 'xunji_current_user';
  static const String _isLoggedInKey = 'xunji_is_logged_in';

  User? get currentUser => _currentUser;
  bool get isLoggedIn => _isLoggedIn;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final isLoggedIn = prefs.getBool(_isLoggedInKey) ?? false;
      final userJson = prefs.getString(_userKey);
      if (isLoggedIn && userJson != null) {
        final userMap = json.decode(userJson) as Map<String, dynamic>;
        _currentUser = User.fromJson(userMap);
        _isLoggedIn = true;
      }
    } catch (e) {
      debugPrint('初始化用户状态失败: $e');
      await _clearUserData();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _lastError = null;
    notifyListeners();
    try {
      final user = await ApiService.login(email, password);
      _currentUser = user;
      _isLoggedIn = true;
      await _saveUserData();
      return true;
    } catch (e) {
      debugPrint('登录错误: $e');
      _lastError = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> register(User user, String password) async {
    _isLoading = true;
    _lastError = null;
    notifyListeners();
    try {
      final registeredUser = await ApiService.register(
        username: user.username,
        email: user.email,
        password: password,
      );
      _currentUser = registeredUser;
      _isLoggedIn = true;
      await _saveUserData();
      return true;
    } catch (e) {
      debugPrint('注册错误: $e');
      _lastError = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void logout() {
    _currentUser = null;
    _isLoggedIn = false;
    _clearUserData();
    notifyListeners();
  }

  void updateUser(User user) {
    _currentUser = user;
    _saveUserData();
    notifyListeners();
  }

  Future<void> _saveUserData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_isLoggedInKey, _isLoggedIn);
    if (_currentUser != null) {
      await prefs.setString(_userKey, json.encode(_currentUser!.toJson()));
    }
  }

  Future<void> _clearUserData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
    await prefs.remove(_isLoggedInKey);
  }
}
