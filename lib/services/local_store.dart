import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../models/building.dart';
import 'api_service.dart';
import 'stash_manager.dart';
import 'user_namespace.dart';

class SyncResult {
  final int synced; // 本次成功上传到云端的本地条目数
  final int remaining; // 仍待同步的条目数
  final String? error; // 同步中断原因（通常为仍然离线）

  const SyncResult(this.synced, this.remaining, this.error);
}

/// 本地镜像存储：建筑/楼层/路网缓存 + 离线新建（待同步）队列。
///
/// 数据全部同时保存在本地：联网拉取成功时刷新缓存；
/// 离线新建的建筑/楼层以 local_ 开头的 id 标记为 pending，
/// 「云端同步」时推送到服务器并替换为真实 id（含暂存视频里的引用）。
class LocalStore {
  static const String _buildingsKey = 'offline_buildings';
  static const String _floorsKey = 'offline_floors';
  static const String _graphPrefix = 'offline_graph_';

  static final LocalStore _instance = LocalStore._internal();
  factory LocalStore() => _instance;
  LocalStore._internal();

  // ---------------- 在线状态（本次 App 运行期间的记忆） ----------------

  bool _onlineKnown = false;
  bool _offline = false;

  /// 是否处于离线模式。离线时数据加载直接读本地缓存，不再发请求等超时。
  bool get isOffline => _offline;

  void markOffline() {
    _offline = true;
    _onlineKnown = true;
  }

  void markOnline() {
    _offline = false;
    _onlineKnown = true;
  }

  /// 数据加载前的连通性检查：
  /// - 已确认离线且非 force：直接返回 false（调用方走缓存，秒开）；
  /// - 首次使用或 force（主动刷新/同步）：3 秒快速探测一次；
  /// - 已确认在线：直接返回 true，请求失败时再降级为离线。
  Future<bool> ensureConnectivity({bool force = false}) async {
    if (_offline && !force) return false;
    if (!_onlineKnown || force) {
      final ok = await ApiService.ping();
      if (ok) {
        markOnline();
      } else {
        markOffline();
      }
    }
    return !_offline;
  }

  /// 统一的建筑加载：在线拉取并合并缓存；离线只读缓存。
  Future<List<Building>> loadBuildings({String? userId, bool force = false}) async {
    if (await ensureConnectivity(force: force)) {
      try {
        final server = await ApiService.getBuildings(userId: userId);
        return await mergeServerBuildings(server);
      } catch (e) {
        if (!ApiService.isOfflineError(e)) rethrow;
        markOffline();
      }
    }
    return cachedBuildings();
  }

  Future<List<FloorInfo>> loadFloors(String buildingId,
      {bool force = false}) async {
    if (await ensureConnectivity(force: force)) {
      try {
        final server = await ApiService.getFloors(buildingId);
        return await mergeServerFloors(buildingId, server);
      } catch (e) {
        if (!ApiService.isOfflineError(e)) rethrow;
        markOffline();
      }
    }
    return cachedFloors(buildingId);
  }

  /// 路网加载：在线拉取并写缓存；离线只读缓存（无缓存返回 null）。
  Future<Map<String, dynamic>?> loadGraphJson(String floorId) async {
    if (await ensureConnectivity()) {
      try {
        final raw = await ApiService.getGraphJson(floorId);
        await saveGraphJson(floorId, raw);
        return raw;
      } catch (e) {
        if (!ApiService.isOfflineError(e)) rethrow;
        markOffline();
      }
    }
    return graphJson(floorId);
  }

  // ---------------- 基础读写 ----------------

  Future<List<Map<String, dynamic>>> _readList(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    final nsKey = '${ns}_$key';
    var raw = prefs.getString(nsKey);
    if (raw == null) {
      // 兼容旧版未按账号隔离的全局缓存：首次使用时迁移给当前账号，
      // 避免升级前离线新建（待同步）的数据丢失。
      final legacy = prefs.getString(key);
      if (legacy != null) {
        await prefs.setString(nsKey, legacy);
        await prefs.remove(key);
        raw = legacy;
      }
    }
    if (raw == null) return [];
    try {
      return (json.decode(raw) as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeList(String key, List<Map<String, dynamic>> list) async {
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    await prefs.setString('${ns}_$key', json.encode(list));
  }

  // ---------------- 建筑 ----------------

  /// 联网拉取成功后合并：服务器数据 + 本地待同步建筑。
  Future<List<Building>> mergeServerBuildings(List<Building> server) async {
    final local = await _readList(_buildingsKey);
    final pending = local.where((e) => e['pending'] == true).toList();
    final list = [
      ...server.map((b) => b.toJson()..['pending'] = false),
      ...pending,
    ];
    await _writeList(_buildingsKey, list);
    return list.map(Building.fromJson).toList();
  }

  Future<List<Building>> cachedBuildings() async {
    return (await _readList(_buildingsKey)).map(Building.fromJson).toList();
  }

  Future<Building> addLocalBuilding(String name) async {
    final local = await _readList(_buildingsKey);
    final item = {
      'id': 'local_b_${DateTime.now().millisecondsSinceEpoch}',
      'name': name,
      'createdAt': DateTime.now().toIso8601String(),
      'floorCount': 0,
      'pending': true,
    };
    local.insert(0, item);
    await _writeList(_buildingsKey, local);
    return Building.fromJson(item);
  }

  /// 重命名建筑：在线重命名成功后同步本地缓存，本地待同步建筑直接改本地。
  Future<void> renameBuilding(String buildingId, String name) async {
    final list = await _readList(_buildingsKey);
    for (final item in list) {
      if (item['id'] == buildingId) item['name'] = name;
    }
    await _writeList(_buildingsKey, list);
  }

  /// 删除建筑及其楼层、路网缓存（服务器删除成功后或本地待同步建筑直接删除）。
  Future<void> removeBuilding(String buildingId) async {
    final buildings = await _readList(_buildingsKey);
    buildings.removeWhere((e) => e['id'] == buildingId);
    await _writeList(_buildingsKey, buildings);

    final floors = await _readList(_floorsKey);
    final floorIds = <String>[];
    floors.removeWhere((e) {
      if (e['buildingId'] != buildingId) return false;
      floorIds.add(e['id'].toString());
      return true;
    });
    await _writeList(_floorsKey, floors);

    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    for (final id in floorIds) {
      await prefs.remove('${ns}_$_graphPrefix$id');
    }
    await prefs.remove('${ns}_$_buildingGraphPrefix$buildingId');
  }

  // ---------------- 楼层 ----------------

  Future<List<FloorInfo>> mergeServerFloors(
      String buildingId, List<FloorInfo> server) async {
    final all = await _readList(_floorsKey);
    all.removeWhere(
        (e) => e['buildingId'] == buildingId && e['pending'] != true);
    all.addAll(server.map((f) => f.toJson()..['pending'] = false));
    await _writeList(_floorsKey, all);
    final result = all
        .where((e) => e['buildingId'] == buildingId)
        .map(FloorInfo.fromJson)
        .toList()
      ..sort((a, b) => a.level.compareTo(b.level));
    return result;
  }

  Future<List<FloorInfo>> cachedFloors(String buildingId) async {
    final result = (await _readList(_floorsKey))
        .where((e) => e['buildingId'] == buildingId)
        .map(FloorInfo.fromJson)
        .toList()
      ..sort((a, b) => a.level.compareTo(b.level));
    return result;
  }

  Future<FloorInfo> addLocalFloor(
      String buildingId, int level, String name) async {
    final all = await _readList(_floorsKey);
    final item = {
      'id': 'local_f_${DateTime.now().millisecondsSinceEpoch}',
      'buildingId': buildingId,
      'level': level,
      'name': name,
      'status': 'empty',
      'nodeCount': 0,
      'pending': true,
    };
    all.add(item);
    await _writeList(_floorsKey, all);
    return FloorInfo.fromJson(item);
  }

  /// 重命名楼层 / 调整楼层号：同步本地缓存；楼层号变化会让整栋楼缓存失效。
  Future<void> renameFloor(String floorId, {String? name, int? level}) async {
    final floors = await _readList(_floorsKey);
    String? buildingId;
    for (final item in floors) {
      if (item['id'] != floorId) continue;
      buildingId = item['buildingId']?.toString();
      if (name != null) item['name'] = name;
      if (level != null) item['level'] = level;
    }
    await _writeList(_floorsKey, floors);
    if (level == null || buildingId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    await prefs.remove('${ns}_$_buildingGraphPrefix$buildingId');
  }

  /// 删除楼层及其路网缓存；整栋楼路网缓存同时失效。
  Future<void> removeFloor(String floorId) async {
    final floors = await _readList(_floorsKey);
    String? buildingId;
    for (final item in floors) {
      if (item['id'] == floorId) buildingId = item['buildingId']?.toString();
    }
    floors.removeWhere((e) => e['id'] == floorId);
    await _writeList(_floorsKey, floors);
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    await prefs.remove('${ns}_$_graphPrefix$floorId');
    if (buildingId != null) {
      await prefs.remove('${ns}_$_buildingGraphPrefix$buildingId');
    }
  }

  // ---------------- 路网缓存 ----------------

  Future<void> saveGraphJson(String floorId, Map<String, dynamic> graph) async {
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    await prefs.setString('${ns}_$_graphPrefix$floorId', json.encode(graph));
  }

  Future<Map<String, dynamic>?> graphJson(String floorId) async {
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    final raw = prefs.getString('${ns}_$_graphPrefix$floorId');
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(json.decode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  // ---------------- 整栋楼路网缓存（离线路由 / 立体总览用） ----------------

  static const String _buildingGraphPrefix = 'offline_building_graph_';

  Future<void> saveBuildingGraphJson(
      String buildingId, Map<String, dynamic> graph) async {
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    await prefs.setString(
        '${ns}_$_buildingGraphPrefix$buildingId', json.encode(graph));
  }

  Future<Map<String, dynamic>?> buildingGraphJson(String buildingId) async {
    final prefs = await SharedPreferences.getInstance();
    final ns = await cacheNamespace();
    final raw = prefs.getString('${ns}_$_buildingGraphPrefix$buildingId');
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(json.decode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  // ---------------- 云端同步 ----------------

  Future<int> pendingCount() async {
    final buildings = await _readList(_buildingsKey);
    final floors = await _readList(_floorsKey);
    return buildings.where((e) => e['pending'] == true).length +
        floors.where((e) => e['pending'] == true).length;
  }

  // ---------------- 一键缓存整栋楼 ----------------

  /// 一键缓存整栋楼：各层路网 + 整栋路网（3D 总览 / 离线路由的数据源）。
  /// 返回成功缓存的楼层数；单层拉取失败不影响其他楼层。
  Future<int> cacheBuilding(String buildingId) async {
    final graph = await ApiService.getBuildingGraphJson(buildingId);
    await saveBuildingGraphJson(buildingId, graph);

    final floors = await ApiService.getFloors(buildingId);
    await mergeServerFloors(buildingId, floors);
    var cached = 0;
    for (final floor in floors) {
      try {
        final raw = await ApiService.getGraphJson(floor.id);
        await saveGraphJson(floor.id, raw);
        cached++;
      } catch (_) {
        // 单层路网拉取失败时保留旧缓存，继续缓存其他楼层。
      }
    }
    return cached;
  }

  // ---------------- 自动重试同步 ----------------

  int _autoSyncFailures = 0;
  DateTime? _lastAutoSyncAt;
  bool _syncInFlight = false;

  /// 有本地待同步数据且能连上服务器时自动上传。
  /// 失败按 15s → 30s → 60s → 120s → 300s 退避，避免离线时反复打服务器；
  /// 没有待同步数据或仍在退避窗口内时返回 null（调用方无需提示）。
  Future<SyncResult?> autoSyncIfNeeded() async {
    final pending = await pendingCount();
    if (pending == 0) {
      _autoSyncFailures = 0;
      return null;
    }
    final shift = _autoSyncFailures > 4 ? 4 : _autoSyncFailures;
    final cooldown = math.min(300, 15 * (1 << shift));
    final last = _lastAutoSyncAt;
    if (last != null &&
        DateTime.now().difference(last).inSeconds < cooldown) {
      return null;
    }
    _lastAutoSyncAt = DateTime.now();
    if (!await ensureConnectivity(force: true)) {
      _autoSyncFailures = math.min(_autoSyncFailures + 1, 5);
      return null;
    }
    final result = await syncPending();
    if (result.error == null) {
      _autoSyncFailures = 0;
    } else {
      _autoSyncFailures = math.min(_autoSyncFailures + 1, 5);
    }
    return result;
  }

  /// 把本地待同步的建筑/楼层推送到云端，并替换所有本地引用
  /// （楼层所属建筑、暂存视频里的建筑/楼层 id）。
  /// 每成功一条立即落盘，避免中途断网导致重复创建。
  Future<SyncResult> syncPending() async {
    // 自动重试与手动同步可能同时触发，避免重复上传同一批数据。
    if (_syncInFlight) {
      return SyncResult(0, await pendingCount(), '同步正在进行中');
    }
    _syncInFlight = true;
    var synced = 0;
    try {
      // 1) 先同步建筑（楼层依赖建筑的真实 id）。
      final buildings = await _readList(_buildingsKey);
      for (final b in buildings.where((e) => e['pending'] == true).toList()) {
        final created = await ApiService.createBuilding(b['name'].toString());
        final oldId = b['id'].toString();
        b['id'] = created.id;
        b['pending'] = false;
        await _writeList(_buildingsKey, buildings);
        // 更新楼层与暂存视频里的建筑引用。
        final floors = await _readList(_floorsKey);
        for (final f in floors) {
          if (f['buildingId'] == oldId) f['buildingId'] = created.id;
        }
        await _writeList(_floorsKey, floors);
        await StashManager().remapIds({oldId: created.id}, const {});
        synced++;
      }

      // 2) 再同步楼层。
      final floors = await _readList(_floorsKey);
      for (final f in floors.where((e) => e['pending'] == true).toList()) {
        final created = await ApiService.createFloor(
          f['buildingId'].toString(),
          (f['level'] as num).toInt(),
          f['name'].toString(),
        );
        final oldId = f['id'].toString();
        f['id'] = created.id;
        f['pending'] = false;
        await _writeList(_floorsKey, floors);
        await StashManager().remapIds(const {}, {oldId: created.id});
        synced++;
      }
      return SyncResult(synced, 0, null);
    } catch (e) {
      final remaining = await pendingCount();
      return SyncResult(synced, remaining, e.toString());
    } finally {
      _syncInFlight = false;
    }
  }
}
