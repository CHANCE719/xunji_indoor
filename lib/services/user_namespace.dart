import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 本地缓存的账号命名空间：每个登录账号一份独立缓存，未登录统一 guest。
/// 避免同一台设备切换账号后互相看到对方的地图库缓存与暂存视频。
Future<String> cacheNamespace() async {
  final prefs = await SharedPreferences.getInstance();
  final loggedIn = prefs.getBool('xunji_is_logged_in') ?? false;
  if (!loggedIn) return 'guest';
  try {
    final raw = prefs.getString('xunji_current_user');
    if (raw != null) {
      final id = json.decode(raw)['id']?.toString();
      if (id != null && id.isNotEmpty) return id;
    }
  } catch (_) {
    // 解析失败按游客处理
  }
  return 'guest';
}
