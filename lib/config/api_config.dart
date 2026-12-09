import 'package:shared_preferences/shared_preferences.dart';

class ApiConfig {
  static const String _baseUrlKey = 'xunji_server_base_url';
  static String _baseUrl = defaultBaseUrl;

  /// 后端运行在 http://192.168.31.30:8000，前端设备需与它处于同一 Wi-Fi。
  /// 如果后端地址变化，可在“设置 -> 服务器地址”里修改。
  static const String defaultBaseUrl = 'http://192.168.31.30:8000';

  static String get baseUrl => _baseUrl;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _baseUrl = prefs.getString(_baseUrlKey) ?? defaultBaseUrl;
  }

  static Future<void> setBaseUrl(String url) async {
    var value = url.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      throw const FormatException('服务器地址需要以 http:// 或 https:// 开头');
    }
    _baseUrl = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_baseUrlKey, value);
  }

  static Uri endpoint(String path, {Map<String, String>? query}) {
    final uri = Uri.parse('$_baseUrl$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      ...query,
    });
  }
}
