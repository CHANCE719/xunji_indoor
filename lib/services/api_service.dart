import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/agent_plan.dart';
import '../models/building.dart';
import '../models/graph_models.dart';
import '../models/localization_result.dart';
import '../models/user.dart';
import '../models/wayfinding_result.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);

  @override
  String toString() => message;
}

class ApiService {
  static const Duration _timeout = Duration(seconds: 20);
  static const Duration _uploadTimeout = Duration(minutes: 15);

  /// 是否为离线/网络类错误（区别于服务器返回的 HTTP 业务错误）。
  static bool isOfflineError(Object error) {
    return error is ApiException &&
        !error.message.startsWith('请求失败（HTTP') &&
        !error.message.startsWith('服务器返回格式');
  }

  /// 登录后保存的 JWT，所有业务请求会带上 Authorization 头。
  static String? _authToken;

  /// 收到 401 时触发，由 App 入口设置为“登出并跳登录页”。
  static VoidCallback? onUnauthorized;

  static void setAuthToken(String? token) {
    _authToken = token;
  }

  static Map<String, String> get _authHeaders => _authToken == null
      ? const <String, String>{}
      : <String, String>{'Authorization': 'Bearer $_authToken'};

  static String _messageFromBody(String body) {
    try {
      final decoded = json.decode(body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String) return detail;
        if (detail is List) {
          return detail
              .map((e) => e is Map ? (e['msg'] ?? e.toString()) : e.toString())
              .join('；');
        }
      }
    } catch (_) {
      // 不是 JSON 响应时使用原文
    }
    return body.isEmpty ? '服务器未返回错误信息' : body;
  }

  static void _ensureSuccess(http.Response response) {
    if (response.statusCode == 401) {
      // token 缺失或过期：通知 App 登出并跳登录页
      onUnauthorized?.call();
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    throw ApiException(
        '请求失败（HTTP ${response.statusCode}）：${_messageFromBody(utf8.decode(response.bodyBytes))}');
  }

  static Map<String, dynamic> _decodeObject(http.Response response) {
    _ensureSuccess(response);
    final decoded = json.decode(utf8.decode(response.bodyBytes));
    if (decoded is Map<String, dynamic>) return decoded;
    throw ApiException('服务器返回格式不是 JSON 对象');
  }

  static List<dynamic> _decodeList(http.Response response) {
    _ensureSuccess(response);
    final decoded = json.decode(utf8.decode(response.bodyBytes));
    if (decoded is List) return decoded;
    throw ApiException('服务器返回格式不是 JSON 数组');
  }

  static Future<http.Response> _get(String path,
      {Map<String, String>? query}) async {
    try {
      return await http
          .get(ApiConfig.endpoint(path, query: query), headers: _authHeaders)
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('请求超时，请检查服务器是否可访问');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('无法连接服务器：$e');
    }
  }

  static Future<http.Response> _postJson(
      String path, Map<String, dynamic> body) async {
    try {
      return await http
          .post(
            ApiConfig.endpoint(path),
            headers: {
              ..._authHeaders,
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: json.encode(body),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('请求超时，请检查服务器是否可访问');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('无法连接服务器：$e');
    }
  }

  static Future<http.Response> _putJson(
      String path, Map<String, dynamic> body) async {
    try {
      return await http
          .put(
            ApiConfig.endpoint(path),
            headers: {
              ..._authHeaders,
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: json.encode(body),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('请求超时，请检查服务器是否可访问');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('无法连接服务器：$e');
    }
  }

  static Future<http.Response> _delete(String path) async {
    try {
      return await http
          .delete(ApiConfig.endpoint(path), headers: _authHeaders)
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('请求超时，请检查服务器是否可访问');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('无法连接服务器：$e');
    }
  }

  /// 健康检查：返回 database / gpu / slam3r 三项状态。
  /// 快速连通性探测（3 秒超时），用于离线模式下避免每个请求都等长超时。
  static Future<bool> ping() async {
    try {
      final response = await http
          .get(ApiConfig.endpoint('/health'))
          .timeout(const Duration(seconds: 3));
      return response.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> health() async {
    try {
      final response = await http
          .get(ApiConfig.endpoint('/api/health'))
          .timeout(const Duration(seconds: 5));
      return _decodeObject(response);
    } on TimeoutException {
      throw ApiException('服务器无响应（5 秒超时）');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('无法连接服务器：$e');
    }
  }

  // ---------------- 用户 ----------------

  /// 返回原始响应体 `{token, user}`，由 UserManager 解析并存 token。
  static Future<Map<String, dynamic>> register({
    required String username,
    required String email,
    required String password,
  }) async {
    final response = await _postJson('/api/auth/register', {
      'username': username,
      'email': email,
      'password': password,
    });
    return _decodeObject(response);
  }

  /// 返回原始响应体 `{token, user}`。
  static Future<Map<String, dynamic>> login(
      String email, String password) async {
    final response = await _postJson('/api/auth/login', {
      'email': email,
      'password': password,
    });
    return _decodeObject(response);
  }

  static Future<User> getUser(String id) async {
    final response = await _get('/api/users/$id');
    return User.fromJson(_decodeObject(response));
  }

  static Future<User> updateUser(User user) async {
    final response = await _putJson('/api/users/${user.id}', {
      'username': user.username,
      'email': user.email,
      'bio': user.bio,
    });
    return User.fromJson(_decodeObject(response));
  }

  // ---------------- 建筑与楼层 ----------------

  static Future<List<Building>> getBuildings({String? userId}) async {
    final response = await _get('/api/buildings',
        query: userId == null ? null : {'userId': userId});
    return _decodeList(response)
        .map((e) => Building.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<Building> createBuilding(String name, {String? userId}) async {
    final response = await _postJson('/api/buildings', {
      'name': name,
      if (userId != null) 'userId': userId,
    });
    return Building.fromJson(_decodeObject(response));
  }

  static Future<void> deleteBuilding(String id) async {
    final response = await _delete('/api/buildings/$id');
    _ensureSuccess(response);
  }

  /// 重命名建筑（地图库管理）。
  static Future<Building> updateBuilding(String id, String name) async {
    final response = await _putJson('/api/buildings/$id', {'name': name});
    return Building.fromJson(_decodeObject(response));
  }

  static Future<List<FloorInfo>> getFloors(String buildingId) async {
    final response = await _get('/api/buildings/$buildingId/floors');
    return _decodeList(response)
        .map((e) => FloorInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<FloorInfo> createFloor(
      String buildingId, int level, String name) async {
    final response = await _postJson('/api/buildings/$buildingId/floors', {
      'level': level,
      'name': name,
    });
    return FloorInfo.fromJson(_decodeObject(response));
  }

  /// 重命名楼层 / 调整楼层号；只传需要修改的字段。
  static Future<FloorInfo> updateFloor(
    String buildingId,
    String floorId, {
    String? name,
    int? level,
  }) async {
    final response =
        await _putJson('/api/buildings/$buildingId/floors/$floorId', {
      if (name != null) 'name': name,
      if (level != null) 'level': level,
    });
    return FloorInfo.fromJson(_decodeObject(response));
  }

  static Future<void> deleteFloor(String buildingId, String floorId) async {
    final response =
        await _delete('/api/buildings/$buildingId/floors/$floorId');
    _ensureSuccess(response);
  }

  /// 本栋楼已有的楼梯：[{id, name, floors:[1,2]}]，用于跨楼层配对连接。
  static Future<List<Map<String, dynamic>>> getBuildingStairs(
      String buildingId) async {
    final response = await _get('/api/buildings/$buildingId/stairs');
    return _decodeList(response)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// 整栋楼的路网：所有楼层节点 + 全部边（含跨层楼梯边），供楼层立体总览。
  static Future<FloorGraph> getBuildingGraph(String buildingId) async {
    final response = await _get('/api/buildings/$buildingId/graph');
    return FloorGraph.fromJson(_decodeObject(response));
  }

  /// 同 getBuildingGraph，但返回原始 JSON，便于写入离线缓存。
  static Future<Map<String, dynamic>> getBuildingGraphJson(
      String buildingId) async {
    final response = await _get('/api/buildings/$buildingId/graph');
    return _decodeObject(response);
  }

  // ---------------- 尺度标定 ----------------

  /// 读取建筑尺度标定：比例系数（重建单位 → 米）与实际层高。
  static Future<BuildingCalibration> getCalibration(
      String buildingId) async {
    final response = await _get('/api/buildings/$buildingId/calibration');
    return BuildingCalibration.fromJson(_decodeObject(response));
  }

  /// 保存尺度标定。传 fromNodeId + toNodeId + realDistanceM 时由后端用
  /// 两点的图上距离换算比例；也可直接传 scaleFactor。返回重算的边数。
  static Future<int> saveCalibration(
    String buildingId, {
    double? scaleFactor,
    double? floorHeightM,
    String? fromNodeId,
    String? toNodeId,
    double? realDistanceM,
  }) async {
    final response = await _putJson('/api/buildings/$buildingId/calibration', {
      if (scaleFactor != null) 'scaleFactor': scaleFactor,
      if (floorHeightM != null) 'floorHeightM': floorHeightM,
      if (fromNodeId != null) 'fromNodeId': fromNodeId,
      if (toNodeId != null) 'toNodeId': toNodeId,
      if (realDistanceM != null) 'realDistanceM': realDistanceM,
    });
    final data = _decodeObject(response);
    return (data['updatedEdges'] as num?)?.toInt() ?? 0;
  }

  // ---------------- 路网 ----------------

  static Future<FloorGraph> getGraph(String floorId) async {
    final response = await _get('/api/floors/$floorId/graph');
    return FloorGraph.fromJson(_decodeObject(response));
  }

  /// 同 getGraph，但返回原始 JSON，便于写入本地离线缓存。
  static Future<Map<String, dynamic>> getGraphJson(String floorId) async {
    final response = await _get('/api/floors/$floorId/graph');
    return _decodeObject(response);
  }

  static Future<void> saveGraph(
    String floorId, {
    required List<Map<String, dynamic>> nodes,
    required List<Map<String, dynamic>> edges,
    List<Map<String, dynamic>> regions = const [],
  }) async {
    final response = await _putJson('/api/floors/$floorId/graph', {
      'nodes': nodes,
      'edges': edges,
      'regions': regions,
    });
    _ensureSuccess(response);
  }

  /// 上传视频重建该楼层路网；supplement=true 表示补拍，后端按同名锚点合并进已有路网。
  static Future<String> reconstructFloor(
    String floorId,
    String videoPath, {
    required List<Map<String, dynamic>> markers,
    bool supplement = false,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      ApiConfig.endpoint('/api/floors/$floorId/reconstruct'),
    );
    request.headers.addAll(_authHeaders);
    request.fields['markers'] = json.encode(markers);
    request.fields['mode'] = supplement ? 'supplement' : 'replace';
    request.files.add(await http.MultipartFile.fromPath('video', videoPath));
    try {
      final streamed = await request.send().timeout(_uploadTimeout);
      final response = await http.Response.fromStream(streamed);
      final data = _decodeObject(response);
      final jobId = data['jobId']?.toString();
      if (jobId == null || jobId.isEmpty) {
        throw ApiException('服务器未返回任务编号');
      }
      return jobId;
    } on TimeoutException {
      throw ApiException('上传超时，请检查网络或缩短视频');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('上传失败：$e');
    }
  }

  static Future<Map<String, dynamic>> getJob(String jobId) async {
    final response = await _get('/api/jobs/$jobId');
    return _decodeObject(response);
  }

  static Future<Map<String, dynamic>> cancelJob(String jobId) async {
    final response = await _postJson('/api/jobs/$jobId/cancel', {});
    _ensureSuccess(response);
    return _decodeObject(response);
  }

  // ---------------- AI 助手 ----------------

  static Future<String> chatAssistant(
    List<Map<String, String>> messages,
  ) async {
    try {
      final response = await http
          .post(
            ApiConfig.endpoint('/api/assistant/chat'),
            headers: {
              ..._authHeaders,
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: json.encode({'messages': messages}),
          )
          .timeout(const Duration(seconds: 70));
      final data = _decodeObject(response);
      final reply = data['reply'];
      if (reply is! String || reply.trim().isEmpty) {
        throw ApiException('AI 未返回内容');
      }
      return reply;
    } on TimeoutException {
      throw ApiException('AI 响应超时，请稍后重试');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('AI 请求失败：$e');
    }
  }

  // ---------------- 全局 AI（一句话办事） ----------------

  /// 把一句话翻译成结构化动作计划；后端负责白名单校验与规则兜底。
  /// [page] / [buildingId] / [floorId] 是界面上下文，帮模型省去「哪栋楼」的追问。
  static Future<AgentPlan> planAgentCommand({
    required String text,
    String? page,
    String? buildingId,
    String? floorId,
    bool offline = false,
  }) async {
    try {
      final response = await http
          .post(
            ApiConfig.endpoint('/api/agent/plan'),
            headers: {
              ..._authHeaders,
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: json.encode({
              'text': text,
              'context': {
                if (page != null) 'page': page,
                if (buildingId != null) 'buildingId': buildingId,
                if (floorId != null) 'floorId': floorId,
                'offline': offline,
              },
            }),
          )
          .timeout(const Duration(seconds: 45));
      return AgentPlan.fromJson(_decodeObject(response));
    } on TimeoutException {
      throw ApiException('AI 理解超时，请稍后重试');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('AI 理解失败：$e');
    }
  }

  /// 执行计划里的单个动作；写动作必须由用户在确认卡同意后再调用。
  static Future<AgentExecutionResult> executeAgentAction({
    required String type,
    Map<String, dynamic> args = const {},
    String? page,
    String? buildingId,
    bool offline = false,
  }) async {
    try {
      final response = await http
          .post(
            ApiConfig.endpoint('/api/agent/execute'),
            headers: {
              ..._authHeaders,
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: json.encode({
              'type': type,
              'args': args,
              'context': {
                if (page != null) 'page': page,
                if (buildingId != null) 'buildingId': buildingId,
                'offline': offline,
              },
            }),
          )
          .timeout(const Duration(seconds: 45));
      return AgentExecutionResult.fromJson(_decodeObject(response));
    } on TimeoutException {
      throw ApiException('执行超时，请稍后重试');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('执行失败：$e');
    }
  }

  // ---------------- 建图质量诊断 ----------------

  /// 建图质量诊断：返回得分、指标（连通、闭环、断头路、点云密度）与建议。
  /// ai=true 时由大模型把人话诊断写在 `diagnosis` 里。
  static Future<Map<String, dynamic>> getFloorQuality(
    String floorId, {
    bool ai = true,
  }) async {
    try {
      final response = await http
          .get(
            ApiConfig.endpoint(
              '/api/floors/$floorId/quality',
              query: {'ai': ai ? 'true' : 'false'},
            ),
            headers: _authHeaders,
          )
          .timeout(const Duration(seconds: 45));
      return _decodeObject(response);
    } on TimeoutException {
      throw ApiException('质量诊断超时，请稍后重试');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('质量诊断失败：$e');
    }
  }

  // ---------------- 摄像头定位 ----------------

  static Future<LocalizationResult> locateByImage({
    required String buildingId,
    required Uint8List imageBytes,
    String? floorId,
  }) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        ApiConfig.endpoint('/api/localization/query'),
      );
      request.headers.addAll(_authHeaders);
      request.fields['buildingId'] = buildingId;
      if (floorId != null && floorId.isNotEmpty) {
        request.fields['floorId'] = floorId;
      }
      request.files.add(
        http.MultipartFile.fromBytes(
          'image',
          imageBytes,
          filename: 'query.jpg',
        ),
      );
      final streamed =
          await request.send().timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed);
      return LocalizationResult.fromJson(_decodeObject(response));
    } on TimeoutException {
      throw ApiException('定位请求超时，请重试');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('定位失败：$e');
    }
  }

  // ---------------- 路线 ----------------

  static Future<RouteResult> getRoute({
    required String buildingId,
    required String startNodeId,
    required String endNodeId,
  }) async {
    final response = await _postJson('/api/route', {
      'buildingId': buildingId,
      'startNodeId': startNodeId,
      'endNodeId': endNodeId,
    });
    return RouteResult.fromJson(_decodeObject(response));
  }

  /// 自然语言寻路：一句话目的地（如「带我去最近的洗手间」）由后端解析成地点并算路线，
  /// 返回结果里带 `ttsText` 供语音播报。不传 startNodeId 时只做地点检索。
  static Future<WayfindingResult> navigateByText({
    required String buildingId,
    required String query,
    String? startNodeId,
  }) async {
    try {
      final response = await http
          .post(
            ApiConfig.endpoint('/api/route/navigate'),
            headers: {
              ..._authHeaders,
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: json.encode({
              'buildingId': buildingId,
              'query': query,
              if (startNodeId != null && startNodeId.isNotEmpty)
                'startNodeId': startNodeId,
            }),
          )
          .timeout(const Duration(seconds: 45));
      return WayfindingResult.fromJson(_decodeObject(response));
    } on TimeoutException {
      throw ApiException('寻路解析超时，请稍后重试');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('寻路失败：$e');
    }
  }

  // ---------------- 地图分享 ----------------

  /// 查询建筑当前的分享码；未分享时 `code` 为 null。
  static Future<Map<String, dynamic>> getBuildingShare(
      String buildingId) async {
    final response = await _get('/api/buildings/$buildingId/share');
    return _decodeObject(response);
  }

  /// 生成（或复用）分享码。
  static Future<Map<String, dynamic>> createBuildingShare(
      String buildingId) async {
    final response = await _postJson('/api/buildings/$buildingId/share', {});
    return _decodeObject(response);
  }

  /// 撤销分享，旧的分享码立即失效。
  static Future<void> revokeBuildingShare(String buildingId) async {
    final response = await _delete('/api/buildings/$buildingId/share');
    _ensureSuccess(response);
  }

  /// 导入前预览分享内容。
  static Future<Map<String, dynamic>> previewShare(String code) async {
    final response =
        await _get('/api/shares/${Uri.encodeComponent(code.trim())}');
    return _decodeObject(response);
  }

  /// 凭分享码导入一份地图副本到当前账号。
  static Future<Map<String, dynamic>> importShare(String code) async {
    final response = await _postJson(
        '/api/shares/${Uri.encodeComponent(code.trim())}/import', {});
    return _decodeObject(response);
  }

  // ---------------- 点云预览 ----------------

  /// 获取降采样后的彩色点云，返回 `{floorId, pointCount, bounds, points}`，
  /// points 中每项为 `[x, y, z, r, g, b]`（rgb 为 0~1 浮点数）。
  static Future<Map<String, dynamic>> getPointCloudSample(
    String floorId, {
    int maxPoints = 30000,
  }) async {
    final response = await _get(
      '/api/floors/$floorId/pointcloud/sample',
      query: {'maxPoints': maxPoints.toString()},
    );
    return _decodeObject(response);
  }
}
