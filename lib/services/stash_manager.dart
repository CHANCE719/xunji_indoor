import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'user_namespace.dart';

/// 一条离线暂存：视频文件（已复制到应用持久目录）+ 采集标记。
class StashItem {
  final String id;
  final String name;
  final String videoPath;
  final List<Map<String, dynamic>> markers;
  final int createdAtMs;
  final double durationSeconds;

  /// 采集时选择的建筑/楼层（可能是 local_ 待同步 id，云端同步后自动替换）。
  final String? buildingId;
  final String? floorId;
  final String? buildingName;
  final String? floorName;

  const StashItem({
    required this.id,
    required this.name,
    required this.videoPath,
    required this.markers,
    required this.createdAtMs,
    required this.durationSeconds,
    this.buildingId,
    this.floorId,
    this.buildingName,
    this.floorName,
  });

  factory StashItem.fromJson(Map<String, dynamic> json) {
    return StashItem(
      id: json['id'].toString(),
      name: (json['name'] ?? '').toString(),
      videoPath: (json['videoPath'] ?? '').toString(),
      markers: (json['markers'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 0,
      buildingId: json['buildingId']?.toString(),
      floorId: json['floorId']?.toString(),
      buildingName: json['buildingName']?.toString(),
      floorName: json['floorName']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'videoPath': videoPath,
        'markers': markers,
        'createdAtMs': createdAtMs,
        'durationSeconds': durationSeconds,
        'buildingId': buildingId,
        'floorId': floorId,
        'buildingName': buildingName,
        'floorName': floorName,
      };

  bool get videoExists => File(videoPath).existsSync();

  DateTime get createdAt => DateTime.fromMillisecondsSinceEpoch(createdAtMs);

  double? get sizeMb {
    final file = File(videoPath);
    if (!file.existsSync()) return null;
    return file.lengthSync() / (1024 * 1024);
  }
}

/// 视频标记暂存库：断网时先把采集内容存本地，联网后再载入上传建图。
class StashManager {
  static const String _key = 'xunji_video_stash';
  static final StashManager _instance = StashManager._internal();

  factory StashManager() => _instance;
  StashManager._internal();

  /// 按账号隔离的暂存索引 key。
  Future<String> _namespacedKey() async {
    final ns = await cacheNamespace();
    return '${ns}_$_key';
  }

  Future<List<StashItem>> items() async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _namespacedKey();
    var raw = prefs.getString(key);
    if (raw == null) {
      // 旧版全局暂存数据迁移给当前账号（视频文件仍在应用目录）。
      final legacy = prefs.getString(_key);
      if (legacy != null) {
        await prefs.setString(key, legacy);
        await prefs.remove(_key);
        raw = legacy;
      }
    }
    if (raw == null) return [];
    try {
      final decoded = json.decode(raw) as List<dynamic>;
      final list = decoded
          .map((e) => StashItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      list.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveAll(List<StashItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _namespacedKey();
    await prefs.setString(
        key, json.encode(items.map((e) => e.toJson()).toList()));
  }

  /// 把视频复制到应用持久目录（相册/相机缓存可能被系统清理），并记录条目。
  Future<StashItem> add({
    required String name,
    required String sourceVideoPath,
    required List<Map<String, dynamic>> markers,
    required double durationSeconds,
    String? buildingId,
    String? floorId,
    String? buildingName,
    String? floorName,
  }) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/stash');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final ext = sourceVideoPath.contains('.')
        ? sourceVideoPath.split('.').last
        : 'mp4';
    final targetPath = '${dir.path}/$id.$ext';
    await File(sourceVideoPath).copy(targetPath);

    final item = StashItem(
      id: id,
      name: name,
      videoPath: targetPath,
      markers: markers
          .map((m) => Map<String, dynamic>.from(m))
          .toList(growable: false),
      createdAtMs: int.parse(id),
      durationSeconds: durationSeconds,
      buildingId: buildingId,
      floorId: floorId,
      buildingName: buildingName,
      floorName: floorName,
    );
    final all = await items();
    all.insert(0, item);
    await _saveAll(all);
    return item;
  }

  /// 云端同步后，把暂存条目里的 local_ 建筑/楼层 id 替换为服务器真实 id。
  Future<void> remapIds(Map<String, String> buildingIdMap,
      Map<String, String> floorIdMap) async {
    if (buildingIdMap.isEmpty && floorIdMap.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final key = await _namespacedKey();
    final raw = prefs.getString(key);
    if (raw == null) return;
    try {
      final decoded = (json.decode(raw) as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      var changed = false;
      for (final m in decoded) {
        final b = m['buildingId']?.toString();
        if (b != null && buildingIdMap.containsKey(b)) {
          m['buildingId'] = buildingIdMap[b];
          changed = true;
        }
        final f = m['floorId']?.toString();
        if (f != null && floorIdMap.containsKey(f)) {
          m['floorId'] = floorIdMap[f];
          changed = true;
        }
      }
      if (changed) {
        await prefs.setString(_key, json.encode(decoded));
      }
    } catch (_) {
      // 映射失败不影响主同步流程
    }
  }

  /// 删除条目并清理视频文件。
  Future<void> remove(String id) async {
    final all = await items();
    StashItem? target;
    all.removeWhere((e) {
      if (e.id == id) {
        target = e;
        return true;
      }
      return false;
    });
    await _saveAll(all);
    final path = target?.videoPath;
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) {
        try {
          await file.delete();
        } catch (_) {
          // 文件清理失败不影响条目删除
        }
      }
    }
  }
}
