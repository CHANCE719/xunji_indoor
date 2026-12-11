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
  String? _token;
  static const String _userKey = 'xunji_current_user';
  static const String _isLoggedInKey = 'xunji_is_logged_in';
  static const String _tokenKey = 'xunji_auth_token';

  User? get currentUser => _currentUser;
  bool get isLoggedIn => _isLoggedIn;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;
  String? get token => _token;

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final isLoggedIn = prefs.getBool(_isLoggedInKey) ?? false;
      final userJson = prefs.getString(_userKey);
      _token = prefs.getString(_tokenKey);
      ApiService.setAuthToken(_token);
      if (isLoggedIn && userJson != null && _token != null) {
        final userMap = json.decode(userJson) as Map<String, dynamic>;
        _currentUser = User.fromJson(userMap);
        _isLoggedIn = true;
      } else {
        // 没有有效 token 视为未登录
        _currentUser = null;
        _isLoggedIn = false;
        ApiService.setAuthToken(null);
        await _clearUserData();
      }
    } catch (e) {
      debugPrint('初始化用户状态失败: $e');
      await _clearUserData();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 从后端 `{token, user}` 响应中保存登录态。
  bool _applyAuthResponse(Map<String, dynamic> body) {
    final token = body['token'];
    final userJson = body['user'];
    if (token is! String || token.isEmpty || userJson is! Map) {
      throw Exception('服务器未返回有效的登录凭证');
    }
    _token = token;
    _currentUser = User.fromJson(Map<String, dynamic>.from(userJson as Map));
    _isLoggedIn = true;
    ApiService.setAuthToken(_token);
    return true;
  }

  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _lastError = null;
    notifyListeners();
    try {
      final body = await ApiService.login(email, password);
      _applyAuthResponse(body);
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
      final body = await ApiService.register(
        username: user.username,
        email: user.email,
        password: password,
      );
      _applyAuthResponse(body);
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
    _token = null;
    ApiService.setAuthToken(null);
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
    if (_token != null) {
      await prefs.setString(_tokenKey, _token!);
    }
  }

  Future<void> _clearUserData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
    await prefs.remove(_isLoggedInKey);
    await prefs.remove(_tokenKey);
  }
}
