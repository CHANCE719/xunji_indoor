import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class HistoryManager {
  static const String _historyKey = 'xunji_history_items';
  static final HistoryManager _instance = HistoryManager._internal();

  factory HistoryManager() => _instance;
  HistoryManager._internal();

  Future<List<Map<String, dynamic>>> getHistoryItems() async {
    final prefs = await SharedPreferences.getInstance();
    final historyJson = prefs.getString(_historyKey);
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
    final items = await getHistoryItems();
    items.insert(0, {
      'id': DateTime.now().millisecondsSinceEpoch.toString(),
      'type': type,
      'title': title,
      'description': description,
      'time': _nowText(),
    });
    await prefs.setString(_historyKey, json.encode(items));
  }

  Future<void> deleteHistoryItem(Map<String, dynamic> item) async {
    final prefs = await SharedPreferences.getInstance();
    final items = await getHistoryItems();
    items.removeWhere((e) => e['id'] == item['id']);
    await prefs.setString(_historyKey, json.encode(items));
  }

  Future<void> clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey);
  }

  String _nowText() {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
  }
}
