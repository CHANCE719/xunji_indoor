import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'user_namespace.dart';

class HistoryManager {
  static const String _historyKey = 'miji_history_items';
  static final HistoryManager _instance = HistoryManager._internal();

  factory HistoryManager() => _instance;
  HistoryManager._internal();

  /// 历史记录按账号隔离：换账号后只看到自己的记录。
  Future<String> _scopedKey() async => '${await cacheNamespace()}_$_historyKey';

  Future<List<Map<String, dynamic>>> getHistoryItems() async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _scopedKey();
    var historyJson = prefs.getString(key);
    if (historyJson == null) {
      // 兼容旧版设备级历史：首次使用时迁移给当前账号，避免升级后旧记录消失。
      final legacy = prefs.getString(_historyKey);
      if (legacy != null) {
        await prefs.setString(key, legacy);
        await prefs.remove(_historyKey);
        historyJson = legacy;
      }
    }
    if (historyJson == null) return [];
    try {
      final decoded = json.decode(historyJson) as List<dynamic>;
      return decoded.cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  Future<void> addHistoryItem({
    required String type,
    required String title,
    required String description,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _scopedKey();
    final items = await getHistoryItems();
    items.insert(0, {
      'id': DateTime.now().millisecondsSinceEpoch.toString(),
      'type': type,
      'title': title,
      'description': description,
      'time': _nowText(),
    });
    await prefs.setString(key, json.encode(items));
  }

  Future<void> deleteHistoryItem(Map<String, dynamic> item) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _scopedKey();
    final items = await getHistoryItems();
    items.removeWhere((e) => e['id'] == item['id']);
    await prefs.setString(key, json.encode(items));
  }

  Future<void> clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(await _scopedKey());
  }

  String _nowText() {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
  }
}
