import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'user_namespace.dart';

/// AI 对话记录：按账号隔离保存在本机，换账号后只看到自己的对话。
class AssistantChatStore {
  static const String _storageKey = 'miji_assistant_chat';
  static const int _maxMessages = 200;

  Future<String> _scopedKey() async => '${await cacheNamespace()}_$_storageKey';

  Future<List<Map<String, dynamic>>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(await _scopedKey());
    if (raw == null) return [];
    try {
      final decoded = json.decode(raw) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<Map<String, dynamic>> messages) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = messages.length > _maxMessages
        ? messages.sublist(messages.length - _maxMessages)
        : messages;
    await prefs.setString(await _scopedKey(), json.encode(trimmed));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(await _scopedKey());
  }
}
