import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'models/building.dart';
import 'services/api_service.dart';
import 'services/history_manager.dart';
import 'services/local_store.dart';
import 'services/stash_manager.dart';
import 'stash_page.dart';
import 'user_manager.dart';
import 'miji_visual_system.dart';

class CapturePage extends StatefulWidget {
  final VoidCallback? onUploaded;
  final bool showBack;

  const CapturePage({
    super.key,
    this.onUploaded,
    this.showBack = false,
  });

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  CameraController? _controller;
  bool _cameraInitializing = true;
  bool _cameraPermissionDenied = false;
  String? _cameraError;

  bool _recording = false;
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  final List<Map<String, dynamic>> _markers = [];

  String? _videoPath;
  bool _videoFromCamera = false;

  List<Building> _buildings = [];
  bool _buildingsLoading = true;
  String? _buildingsError;
  String? _buildingId;
  bool _offline = false;

  List<FloorInfo> _floors = [];
  bool _floorsLoading = false;
  String? _floorsError;
  String? _floorId;

  bool _uploading = false;
  String? _uploadError;
  String? _jobId;
  String? _loadedStashId; // 当前视频若来自暂存库，上传成功后删除对应条目
  Map<String, dynamic>? _job;
  Timer? _jobTimer;
  bool _cancelling = false;

  // 建图质量诊断
  Map<String, dynamic>? _quality;
  bool _qualityLoading = false;
  String? _qualityError;

  // 补拍模式：本次上传追加到已有路网，而不是整层覆盖
  bool _supplementMode = false;
  List<String> _supplementTargets = const [];
  int? _qualityBeforeScore;

  @override
  void initState() {
    super.initState();
    _initCamera();
    _loadBuildings();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _jobTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    setState(() {
      _cameraInitializing = true;
      _cameraError = null;
      _cameraPermissionDenied = false;
    });
    if (kIsWeb) {
      setState(() {
        _cameraInitializing = false;
        _cameraError = '网页端不支持相机录制，请使用手机 App';
      });
      return;
    }
    try {
      final cameraStatus = await Permission.camera.request();
      final micStatus = await Permission.microphone.request();
      if (cameraStatus.isPermanentlyDenied || micStatus.isPermanentlyDenied) {
        setState(() {
          _cameraInitializing = false;
          _cameraPermissionDenied = true;
          _cameraError = '相机或麦克风权限被永久拒绝，请到系统设置中开启';
        });
        return;
      }
      if (!cameraStatus.isGranted || !micStatus.isGranted) {
        setState(() {
          _cameraInitializing = false;
          _cameraError = '需要相机和麦克风权限才能录制';
        });
        return;
      }
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() {
          _cameraInitializing = false;
          _cameraError = '未检测到可用相机';
        });
        return;
      }
      final camera = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: true,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _cameraInitializing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cameraInitializing = false;
        _cameraError = '相机初始化失败：$e';
      });
    }
  }

  Future<void> _startRecording() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.startVideoRecording();
      _markers.clear();
      _stopwatch
        ..reset()
        ..start();
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!mounted) return;
        setState(() => _elapsed = _stopwatch.elapsed);
      });
      setState(() {
        _recording = true;
        _videoPath = null;
        _videoFromCamera = true;
        _uploadError = null;
        _job = null;
        _jobId = null;
        _loadedStashId = null;
      });
    } catch (e) {
      _showSnack('开始录制失败：$e');
    }
  }

  Future<void> _stopRecording() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final file = await controller.stopVideoRecording();
      _stopwatch.stop();
      _ticker?.cancel();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _elapsed = _stopwatch.elapsed;
        _videoPath = file.path;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _recording = false);
      _showSnack('停止录制失败：$e');
    }
  }

  Future<String?> _promptMarkerName(String defaultName,
      {String title = '添加采集标记', String label = '标记名称'}) async {
    final controller = TextEditingController(text: defaultName);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('添加')),
        ],
      ),
    );
  }

  /// 同一次采集（同一楼层）内标记点名称不能重复，避免总览图和导航选点混淆。
  bool _hasMarkerName(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return false;
    return _markers
        .any((m) => m['name'].toString().trim().toLowerCase() == key);
  }

  Future<void> _addMarker(String type, String defaultName) async {
    if (!_recording) {
      _showSnack('请先开始录制，再添加标记');
      return;
    }
    final name = await _promptMarkerName(defaultName);
    if (name == null || name.isEmpty) return;
    if (_hasMarkerName(name)) {
      _showSnack('标记点名称「$name」已存在，同一楼层内不能重名');
      return;
    }
    setState(() {
      _markers.add({
        'type': type,
        'name': name,
        'timestampSeconds':
            (_stopwatch.elapsedMilliseconds / 1000.0).toStringAsFixed(2),
      });
    });
  }

  void _addStairsMarker(String name, {String? stairId}) {
    if (_hasMarkerName(name)) {
      _showSnack('标记点名称「$name」已存在，同一楼层内不能重名');
      return;
    }
    setState(() {
      _markers.add({
        'type': 'stairs',
        'name': name,
        'stairId': stairId,
        'timestampSeconds':
            (_stopwatch.elapsedMilliseconds / 1000.0).toStringAsFixed(2),
      });
    });
  }

  /// 「楼层切换」：列出本栋楼已有楼梯，一键选同名即可跨层连接；也可新建。
  Future<void> _pickFloorSwitchStair() async {
    if (!_recording) {
      _showSnack('请先开始录制，再添加标记');
      return;
    }
    final buildingId = _buildingId;
    if (buildingId == null) {
      _showSnack('请先选择建筑');
      return;
    }
    List<Map<String, dynamic>> stairs = [];
    String? loadError;
    var fromCache = false;
    if (await LocalStore().ensureConnectivity()) {
      try {
        stairs = await ApiService.getBuildingStairs(buildingId);
      } catch (e) {
        if (ApiService.isOfflineError(e)) {
          LocalStore().markOffline();
          stairs = await _cachedStairs(buildingId);
          fromCache = true;
        } else {
          loadError = e.toString();
        }
      }
    } else {
      // 离线：从本地缓存的路网推导已有楼梯，不等待网络超时。
      stairs = await _cachedStairs(buildingId);
      fromCache = true;
    }
    if (!mounted) return;

    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('连接楼梯到其他楼层'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  '选择后会在当前位置标记一个点，并链接到该楼梯在其他楼层的点。',
                  style: TextStyle(color: MijiColors.subText, fontSize: 12),
                ),
              ),
              if (fromCache)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('离线模式：楼梯列表来自本地缓存',
                      style: TextStyle(color: MijiColors.blue, fontSize: 11)),
                ),
              if (loadError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('加载已有楼梯失败：$loadError',
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              if (stairs.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('本楼还没有楼梯标记，可点击下方「新建楼梯」；'
                      '之后在其他楼层录制时选择同一个楼梯，两个点就会连接起来。'),
                ),
              ...stairs.map((s) {
                final name = s['name'].toString();
                final floors =
                    (s['floors'] as List? ?? []).map((e) => '${e}层').join('、');
                return ListTile(
                  dense: true,
                  title: Text(name),
                  subtitle: floors.isEmpty ? null : Text('已在 $floors'),
                  trailing:
                      const Icon(Icons.link_rounded, color: MijiColors.mint),
                  onTap: () =>
                      Navigator.pop(context, {'name': name, 'id': s['id']}),
                );
              }),
              const Divider(),
              ListTile(
                dense: true,
                leading:
                    const Icon(Icons.add_rounded, color: MijiColors.blue),
                title: const Text('新建楼梯…'),
                onTap: () => Navigator.pop(context, {'new': true}),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
        ],
      ),
    );
    if (picked == null) return;
    if (picked['new'] == true) {
      final name = await _promptMarkerName('楼梯');
      if (name == null || name.isEmpty) return;
      _addStairsMarker(name);
      _showSnack('已在当前位置打点，之后在其他楼层选择楼梯「$name」即可连成跨层通道');
    } else {
      final name = picked['name'].toString();
      final stairId = (picked['id'] ?? '').toString().trim();
      _addStairsMarker(name, stairId: stairId.isEmpty ? null : stairId);
      _showSnack('已打点，并链接到楼梯「$name」在其他楼层的点');
    }
  }

  /// 从本地缓存的路网推导本栋楼已有楼梯（离线时使用）：
  /// 优先读整栋缓存，否则合并各楼层的缓存图；按 stairId 分组，
  /// 没有 stairId 的旧数据按名称分组，收集所在楼层。
  Future<List<Map<String, dynamic>>> _cachedStairs(String buildingId) async {
    final groups = <String, Map<String, dynamic>>{};
    void collect(Map<String, dynamic> raw) {
      for (final n in raw['nodes'] as List? ?? const []) {
        if (n is! Map || n['type'] != 'stairs') continue;
        final name = (n['name'] ?? '').toString().trim();
        final stairId = (n['stairId'] ?? '').toString().trim();
        final key = stairId.isNotEmpty
            ? 'id:$stairId'
            : (name.isEmpty ? '' : 'name:${name.toLowerCase()}');
        if (key.isEmpty) continue;
        final level = (n['level'] as num?)?.toInt() ?? 0;
        final entry = groups.putIfAbsent(
          key,
          () => {
            'id': stairId.isEmpty ? null : stairId,
            'name': name,
            'floors': <int>{},
          },
        );
        if ((entry['name'] as String).isEmpty && name.isNotEmpty) {
          entry['name'] = name;
        }
        (entry['floors'] as Set<int>).add(level);
      }
    }

    final whole = await LocalStore().buildingGraphJson(buildingId);
    if (whole != null) {
      collect(whole);
    } else {
      for (final floor in _floors) {
        final raw = await LocalStore().graphJson(floor.id);
        if (raw != null) collect(raw);
      }
    }
    final result = groups.values
        .map((entry) => {
              'id': entry['id'],
              'name': (entry['name'] as String).isEmpty
                  ? '未命名楼梯'
                  : entry['name'],
              'floors': (entry['floors'] as Set<int>).toList()..sort(),
            })
        .toList();
    result
        .sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    return result;
  }

  Future<void> _pickFromGallery() async {
    if (_recording) return;
    final picked = await ImagePicker().pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(minutes: 5),
    );
    if (picked == null) return;
    setState(() {
      _videoPath = picked.path;
      _videoFromCamera = false;
      _markers.clear();
      _job = null;
      _jobId = null;
      _uploadError = null;
      _loadedStashId = null;
    });
    _showSnack('已选择相册视频；会自动识别语音中的门口/楼梯并生成标记');
  }

  Future<void> _loadBuildings() async {
    setState(() {
      _buildingsLoading = true;
      _buildingsError = null;
    });
    try {
      final userId =
          Provider.of<UserManager>(context, listen: false).currentUser?.id;
      final buildings = await LocalStore().loadBuildings(userId: userId);
      if (!mounted) return;
      setState(() {
        _buildings = buildings;
        _buildingsLoading = false;
        _offline = LocalStore().isOffline;
        _buildingId = buildings.any((e) => e.id == _buildingId)
            ? _buildingId
            : (buildings.isEmpty ? null : buildings.first.id);
      });
      if (_buildingId != null) {
        await _loadFloors(_buildingId!);
      } else {
        setState(() {
          _floors = [];
          _floorId = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _buildingsError = e.toString();
        _buildingsLoading = false;
      });
    }
  }

  Future<void> _loadFloors(String buildingId) async {
    setState(() {
      _floorsLoading = true;
      _floorsError = null;
    });
    try {
      final floors = await LocalStore().loadFloors(buildingId);
      if (!mounted) return;
      final selected = floors.any((e) => e.id == _floorId)
          ? _floorId
          : (floors.isEmpty ? null : floors.first.id);
      setState(() {
        _floors = floors;
        _floorsLoading = false;
        _floorId = selected;
      });
      // 首次进入页面会自动选中第一层，这里顺手把已建好楼层的质量概览拉出来，
      // 否则用户不改楼层就永远看不到诊断卡。
      final selectedFloors =
          floors.where((item) => item.id == selected).toList();
      if (selectedFloors.isNotEmpty &&
          !selectedFloors.first.pending &&
          selectedFloors.first.status == 'ready') {
        await _loadQuality(ai: false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _floorsError = e.toString();
        _floorsLoading = false;
      });
    }
  }

  Future<void> _createBuilding() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新建建筑'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '建筑名称'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: () =>
                  Navigator.pop(context, controller.text.trim()),
              child: const Text('创建')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    if (!await LocalStore().ensureConnectivity()) {
      // 已确认离线：立即本地保存并反馈，不等待网络超时。
      final local = await LocalStore().addLocalBuilding(name);
      await _loadBuildings();
      if (!mounted) return;
      setState(() => _buildingId = local.id);
      await _loadFloors(local.id);
      _showSnack('当前离线：建筑已存本地，联网后在首页点「云端同步」上传');
      return;
    }
    try {
      final userId =
          Provider.of<UserManager>(context, listen: false).currentUser?.id;
      final building = await ApiService.createBuilding(name, userId: userId);
      await _loadBuildings();
      if (!mounted) return;
      setState(() => _buildingId = building.id);
      await _loadFloors(building.id);
      _showSnack('建筑已创建');
    } catch (e) {
      if (ApiService.isOfflineError(e)) {
        // 离线：先存本地（待同步），云端同步时自动上传。
        final local = await LocalStore().addLocalBuilding(name);
        await _loadBuildings();
        if (!mounted) return;
        setState(() => _buildingId = local.id);
        await _loadFloors(local.id);
        _showSnack('当前离线：建筑已存本地，联网后在首页点「云端同步」上传');
      } else {
        _showSnack('创建建筑失败：$e');
      }
    }
  }

  Future<void> _createFloor() async {
    final buildingId = _buildingId;
    if (buildingId == null) {
      _showSnack('请先创建或选择建筑');
      return;
    }
    final levelController = TextEditingController(
        text: (_floors.isEmpty
                ? 1
                : _floors.map((e) => e.level).reduce((a, b) => a > b ? a : b) + 1)
            .toString());
    final nameController = TextEditingController(text: '走廊');
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新建楼层'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: levelController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '楼层数字（如 1、-1）'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: '楼层名称'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('创建')),
        ],
      ),
    );
    if (created != true) return;
    final level = int.tryParse(levelController.text.trim());
    final name = nameController.text.trim();
    if (level == null || name.isEmpty) {
      _showSnack('楼层数字或名称不合法');
      return;
    }
    if (!await LocalStore().ensureConnectivity()) {
      final local = await LocalStore().addLocalFloor(buildingId, level, name);
      await _loadFloors(buildingId);
      if (!mounted) return;
      setState(() => _floorId = local.id);
      _showSnack('当前离线：楼层已存本地，联网后在首页点「云端同步」上传');
      return;
    }
    try {
      final floor = await ApiService.createFloor(buildingId, level, name);
      await _loadFloors(buildingId);
      if (!mounted) return;
      setState(() => _floorId = floor.id);
      _showSnack('楼层已创建');
    } catch (e) {
      if (ApiService.isOfflineError(e)) {
        final local = await LocalStore().addLocalFloor(buildingId, level, name);
        await _loadFloors(buildingId);
        if (!mounted) return;
        setState(() => _floorId = local.id);
        _showSnack('当前离线：楼层已存本地，联网后在首页点「云端同步」上传');
      } else {
        _showSnack('创建楼层失败：$e');
      }
    }
  }

  /// 离线暂存：把当前视频与标记保存到本地暂存库，联网后再上传。
  Future<void> _saveToStash() async {
    final videoPath = _videoPath;
    if (videoPath == null || _recording) {
      _showSnack('请先录制或选择视频');
      return;
    }
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final name = await _promptMarkerName(
      '采集 ${now.month}月${now.day}日 ${two(now.hour)}:${two(now.minute)}',
      title: '存入暂存库',
      label: '名称',
    );
    if (name == null || name.isEmpty) return;
    String? buildingName;
    for (final b in _buildings) {
      if (b.id == _buildingId) {
        buildingName = b.name;
        break;
      }
    }
    String? floorName;
    for (final f in _floors) {
      if (f.id == _floorId) {
        floorName = '${f.level}层·${f.name}';
        break;
      }
    }
    try {
      await StashManager().add(
        name: name,
        sourceVideoPath: videoPath,
        markers: _markers,
        durationSeconds: _elapsed.inMilliseconds / 1000.0,
        buildingId: _buildingId,
        floorId: _floorId,
        buildingName: buildingName,
        floorName: floorName,
      );
      _showSnack('已存入暂存库，联网后点「暂存库」载入上传');
    } catch (e) {
      _showSnack('暂存失败：$e');
    }
  }

  /// 打开暂存库；选择「载入上传」后把视频和标记装回当前页面。
  Future<void> _openStash() async {
    if (_recording) {
      _showSnack('请先停止录制');
      return;
    }
    final item = await Navigator.of(context).push<StashItem>(
      MaterialPageRoute(builder: (_) => const StashPage()),
    );
    if (item == null || !mounted) return;
    if (!item.videoExists) {
      _showSnack('该暂存视频文件已丢失');
      return;
    }
    setState(() {
      _videoPath = item.videoPath;
      _videoFromCamera = false;
      _markers
        ..clear()
        ..addAll(item.markers.map((m) => Map<String, dynamic>.from(m)));
      _loadedStashId = item.id;
      _job = null;
      _jobId = null;
      _uploadError = null;
      _elapsed = Duration(milliseconds: (item.durationSeconds * 1000).round());
    });
    // 暂存时若关联了建筑/楼层，自动选中（待同步的本地建筑也能选中，
    // 上传时会提示先做云端同步）。
    final stashBuildingId = item.buildingId;
    if (stashBuildingId != null &&
        _buildings.any((b) => b.id == stashBuildingId)) {
      setState(() => _buildingId = stashBuildingId);
      await _loadFloors(stashBuildingId);
      if (!mounted) return;
      final stashFloorId = item.floorId;
      if (stashFloorId != null &&
          _floors.any((f) => f.id == stashFloorId)) {
        setState(() => _floorId = stashFloorId);
      }
    }
    _showSnack('已载入「${item.name}」，请选择建筑与楼层后点击「上传并重建路网」');
  }

  Future<void> _upload() async {
    final floorId = _floorId;
    final videoPath = _videoPath;
    if (floorId == null) {
      _showSnack('请先选择楼层');
      return;
    }
    if (floorId.startsWith('local_')) {
      _showSnack('该楼层还未同步到服务器，请联网后在首页点「云端同步」');
      return;
    }
    if (!await LocalStore().ensureConnectivity()) {
      _showSnack('当前离线，无法上传建图。可点「存入暂存库」，联网后再上传');
      return;
    }
    if (videoPath == null) {
      _showSnack('请先录制或选择视频');
      return;
    }
    if (_recording) {
      _showSnack('请先停止录制');
      return;
    }
    setState(() {
      _uploading = true;
      _uploadError = null;
      _job = null;
      _jobId = null;
      // 记录补拍前的分数，重建后展示「较上次 ±N 分」
      _qualityBeforeScore = (_quality?['score'] as num?)?.toInt();
      _clearQuality();
    });
    try {
      final jobId = await ApiService.reconstructFloor(
        floorId,
        videoPath,
        markers: _markers,
        supplement: _supplementMode,
      );
      if (!mounted) return;
      setState(() => _jobId = jobId);
      final stashId = _loadedStashId;
      if (stashId != null) {
        // 暂存视频已成功提交服务器，删除本地副本并清空编辑状态。
        await StashManager().remove(stashId);
        if (!mounted) return;
        setState(() {
          _loadedStashId = null;
          _videoPath = null;
          _markers.clear();
        });
      }
      await HistoryManager().addHistoryItem(
        type: '地图重建',
        title: '提交重建任务',
        description: '楼层 $floorId，标记 ${_markers.length} 个',
      );
      _startPolling(jobId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploadError = ApiService.isOfflineError(e)
            ? '当前离线，无法上传建图。可点「存入暂存库」保存视频与标记，联网后再上传'
            : e.toString();
        _uploading = false;
      });
    }
  }

  void _startPolling(String jobId) {
    _jobTimer?.cancel();
    _cancelling = false;
    _pollJob(jobId);
    _jobTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _pollJob(jobId);
    });
  }

  Future<void> _cancelJob() async {
    final jobId = _jobId;
    if (jobId == null || _cancelling) return;
    setState(() => _cancelling = true);
    try {
      final job = await ApiService.cancelJob(jobId);
      if (!mounted) return;
      setState(() {
        _job = job;
        _cancelling = false;
      });
      _showSnack('已请求取消，正在停止任务');
    } catch (e) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      _showSnack('取消失败：$e');
    }
  }

  Future<void> _pollJob(String jobId) async {
    try {
      final job = await ApiService.getJob(jobId);
      if (!mounted) return;
      setState(() => _job = job);
      final status = job['status']?.toString();
      if (status == 'succeeded') {
        _jobTimer?.cancel();
        final wasSupplement = _supplementMode;
        setState(() {
          _uploading = false;
          if (wasSupplement) {
            _supplementMode = false;
            _supplementTargets = const [];
          }
        });
        final floorId = _floorId;
        if (floorId != null) {
          await HistoryManager().addHistoryItem(
            type: '地图重建',
            title: wasSupplement ? '补拍合并完成' : '重建完成',
            description: wasSupplement ? '本次扫描已追加到该楼层路网' : '楼层路网已生成',
          );
        }
        _showSnack(wasSupplement ? '补拍已合并到本层路网' : '重建完成，路网已生成');
        widget.onUploaded?.call();
        // 重建完成后自动跑一次质量诊断，直接在任务卡下方展示
        await _loadQuality(ai: true);
      } else if (status == 'failed') {
        _jobTimer?.cancel();
        setState(() {
          _uploading = false;
          _cancelling = false;
          _uploadError =
              (job['message'] ?? '重建失败，请查看服务器日志').toString();
        });
      } else if (status == 'cancelled') {
        _jobTimer?.cancel();
        setState(() {
          _uploading = false;
          _cancelling = false;
        });
        _showSnack('任务已取消');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadError = e.toString());
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 拉取当前楼层的建图质量诊断；ai=true 时才请大模型写人话建议。
  Future<void> _loadQuality({bool ai = true}) async {
    final floorId = _floorId;
    if (floorId == null || _qualityLoading) return;
    if (floorId.startsWith('local_')) {
      setState(() => _qualityError = '本地新建的楼层还没同步到云端，先上传建图后再诊断');
      return;
    }
    if (!await LocalStore().ensureConnectivity()) {
      if (!mounted) return;
      setState(() => _qualityError = '离线时不支持质量诊断，联网后再试');
      return;
    }
    setState(() {
      _qualityLoading = true;
      _qualityError = null;
    });
    try {
      final data = await ApiService.getFloorQuality(floorId, ai: ai);
      if (!mounted) return;
      setState(() {
        _quality = data;
        _qualityLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _qualityError = e.toString();
        _qualityLoading = false;
      });
    }
  }

  void _clearQuality() {
    _quality = null;
    _qualityError = null;
  }

  /// 切换楼层：清掉旧的诊断结果，已建好的楼层顺手拉一份规则版概览。
  Future<void> _onFloorChanged(String? id) async {
    if (id == null || id == _floorId) return;
    setState(() {
      _floorId = id;
      _clearQuality();
      _supplementMode = false;
      _supplementTargets = const [];
      _qualityBeforeScore = null;
    });
    FloorInfo? floor;
    for (final item in _floors) {
      if (item.id == id) {
        floor = item;
        break;
      }
    }
    if (floor != null && !floor.pending && floor.status == 'ready') {
      await _loadQuality(ai: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MijiScaffold(
      title: '采集建图',
      subtitle: '录制视频并上传，后端生成点云与路网',
      showBack: widget.showBack,
      actions: [
        _RoundAction(
          icon: Icons.refresh_rounded,
          onTap: () {
            _loadBuildings();
            if (_cameraError != null && !_cameraPermissionDenied) {
              _initCamera();
            }
          },
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBuildingFloorCard(),
            const SizedBox(height: 14),
            _buildCameraCard(),
            const SizedBox(height: 14),
            _buildRecordControls(),
            const SizedBox(height: 14),
            _buildMarkerControls(),
            if (_markers.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildMarkerList(),
            ],
            if (_videoPath != null) ...[
              const SizedBox(height: 12),
              _buildVideoInfo(),
            ],
            const SizedBox(height: 14),
            if (_supplementMode) ...[
              _buildSupplementBanner(),
              const SizedBox(height: 10),
            ],
            MijiPrimaryButton(
              text: _uploading
                  ? '上传/处理中...'
                  : (_supplementMode ? '上传并追加到本层' : '上传并重建路网'),
              icon: _uploading ? null : Icons.cloud_upload_rounded,
              onPressed: (_uploading ||
                      _videoPath == null ||
                      _floorId == null ||
                      _recording)
                  ? null
                  : _upload,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (_videoPath == null || _recording)
                        ? null
                        : _saveToStash,
                    icon: const Icon(Icons.archive_rounded, size: 18),
                    label: const Text('存入暂存库'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _openStash,
                    icon: const Icon(Icons.video_library_rounded, size: 18),
                    label: const Text('暂存库'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              '没网时先「存入暂存库」离线保存视频与标记；联网后打开「暂存库」载入，再上传建图',
              style: TextStyle(color: MijiColors.subText, fontSize: 11),
            ),
            if (_uploadError != null) ...[
              const SizedBox(height: 10),
              _buildErrorCard(_uploadError!),
            ],
            if (_job != null) ...[
              const SizedBox(height: 12),
              _buildJobCard(),
            ],
            const SizedBox(height: 12),
            _buildQualityCard(),
            const SizedBox(height: 100),
          ],
        ),
      ),
    );
  }

  Widget _buildBuildingFloorCard() {
    return FrostCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_offline)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                '离线模式：显示本地数据；新建建筑/楼层与录制都可用，'
                '内容将在「云端同步」后上传；上传建图需联网',
                style: TextStyle(color: MijiColors.coral, fontSize: 11),
              ),
            ),
          Row(
            children: [
              const Icon(Icons.apartment_rounded, color: MijiColors.blue),
              const SizedBox(width: 8),
              const Text('目标建筑与楼层',
                  style: TextStyle(
                      color: MijiColors.ink,
                      fontWeight: FontWeight.w900)),
              const Spacer(),
              TextButton.icon(
                onPressed: _createBuilding,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('建筑'),
              ),
            ],
          ),
          if (_buildingsLoading)
            const LinearProgressIndicator(minHeight: 3)
          else if (_buildingsError != null)
            _buildErrorCard(_buildingsError!)
          else if (_buildings.isEmpty)
            const Text('暂无建筑，请点击右上角“建筑”新建',
                style:
                    TextStyle(color: MijiColors.subText, fontSize: 13))
          else
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _buildingId,
                items: _buildings
                    .map((building) => DropdownMenuItem(
                          value: building.id,
                          child: Text(building.name,
                              overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (id) {
                  if (id == null) return;
                  setState(() {
                    _buildingId = id;
                    _clearQuality();
                    _supplementMode = false;
                    _supplementTargets = const [];
                    _qualityBeforeScore = null;
                  });
                  _loadFloors(id);
                },
              ),
            ),
          const Divider(height: 20),
          Row(
            children: [
              const Icon(Icons.layers_rounded, color: MijiColors.purple),
              const SizedBox(width: 8),
              const Text('楼层',
                  style: TextStyle(
                      color: MijiColors.ink,
                      fontWeight: FontWeight.w900)),
              const Spacer(),
              TextButton.icon(
                onPressed: _createFloor,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('楼层'),
              ),
            ],
          ),
          if (_floorsLoading)
            const LinearProgressIndicator(minHeight: 3)
          else if (_floorsError != null)
            _buildErrorCard(_floorsError!)
          else if (_floors.isEmpty)
            const Text('该建筑暂无楼层，请点击“楼层”新建',
                style:
                    TextStyle(color: MijiColors.subText, fontSize: 13))
          else
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _floorId,
                items: _floors
                    .map((floor) => DropdownMenuItem(
                          value: floor.id,
                          child: Text(
                              '${floor.level} 层 · ${floor.name}（${_floorStatusText(floor.status)}）',
                              overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: _onFloorChanged,
              ),
            ),
        ],
      ),
    );
  }

  String _floorStatusText(String status) {
    switch (status) {
      case 'ready':
        return '已有路网';
      case 'processing':
        return '处理中';
      case 'failed':
        return '上次失败';
      default:
        return '空';
    }
  }

  Widget _buildCameraCard() {
    return FrostCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          height: 300,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: Colors.black,
                child: _buildCameraView(),
              ),
              if (_recording)
                Positioned(
                  top: 12,
                  left: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(.55),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                              color: Colors.red, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Text(_formatDuration(_elapsed),
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              Positioned(
                bottom: 10,
                left: 0,
                right: 0,
                child: Center(
                  child: Text(
                    _recording
                        ? '录制中，可实时添加门/楼梯标记'
                        : '建议缓慢横向扫视走廊，保持画面稳定',
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraView() {
    if (_cameraInitializing) {
      return const Center(
        child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(Colors.white)),
      );
    }
    if (_cameraError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_rounded,
                  color: Colors.white70, size: 48),
              const SizedBox(height: 10),
              Text(_cameraError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 10),
              if (_cameraPermissionDenied)
                TextButton(
                  onPressed: openAppSettings,
                  child: const Text('打开系统设置'),
                )
              else
                TextButton(
                  onPressed: _initCamera,
                  child: const Text('重试'),
                ),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: Text('相机未就绪',
            style: TextStyle(color: Colors.white70)),
      );
    }
    final previewSize = controller.value.previewSize;
    if (previewSize == null) {
      return const Center(
        child: Text('相机预览不可用',
            style: TextStyle(color: Colors.white70)),
      );
    }
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: previewSize.height,
          height: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  Widget _buildRecordControls() {
    return Row(
      children: [
        Expanded(
          child: MijiPrimaryButton(
            text: _recording ? '停止录制' : '开始录制',
            icon: _recording ? Icons.stop_rounded : Icons.fiber_manual_record,
            onPressed: _cameraInitializing || _cameraError != null
                ? null
                : (_recording ? _stopRecording : _startRecording),
          ),
        ),
        const SizedBox(width: 12),
        FrostCard(
          radius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          onTap: _recording ? null : _pickFromGallery,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.video_library_rounded, color: MijiColors.blue),
              SizedBox(height: 4),
              Text(
                '选择视频',
                style: TextStyle(
                  color: MijiColors.blue,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMarkerControls() {
    final buttons = [
      ('门', Icons.door_front_door_rounded, MijiColors.coral, '门'),
      ('楼梯', Icons.stairs_rounded, MijiColors.purple, '楼梯'),
      ('标记点', Icons.place_rounded, MijiColors.blue, '标注点'),
      ('楼层切换', Icons.swap_vert_rounded, MijiColors.mint, '楼层切换'),
    ];
    return FrostCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('采集标记（需在录制中）',
              style: TextStyle(
                  color: MijiColors.ink, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          const Text(
            '「楼层切换」会在当前位置标记一个点，并链接到所选楼梯在其他楼层的点；'
            '同一楼层内标记点名称不能重复',
            style: TextStyle(color: MijiColors.subText, fontSize: 11),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: buttons.map((item) {
              final isFloorSwitch = item.$4 == '楼层切换';
              return OutlinedButton.icon(
                onPressed: _recording
                    ? (isFloorSwitch
                        ? _pickFloorSwitchStair
                        : () => _addMarker(
                            item.$4 == '门'
                                ? 'door'
                                : item.$4 == '楼梯'
                                    ? 'stairs'
                                    : 'landmark',
                            item.$4))
                    : null,
                icon: Icon(item.$2, size: 18, color: item.$3),
                label: Text(item.$1),
                style: OutlinedButton.styleFrom(
                  foregroundColor: MijiColors.ink,
                  side: BorderSide(color: item.$3.withOpacity(.5)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildMarkerList() {
    return FrostCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('已添加 ${_markers.length} 个标记',
              style: const TextStyle(
                  color: MijiColors.ink, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          ..._markers.asMap().entries.map((entry) {
            final index = entry.key;
            final marker = entry.value;
            final seconds =
                double.tryParse(marker['timestampSeconds'].toString()) ?? 0;
            return Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                      color: MijiColors.blue, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${marker['name']} · ${_formatSeconds(seconds)}',
                    style: const TextStyle(
                        color: MijiColors.text, fontSize: 13),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      setState(() => _markers.removeAt(index)),
                  icon: const Icon(Icons.close_rounded,
                      size: 18, color: MijiColors.subText),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildVideoInfo() {
    final name = _videoPath!.split(RegExp(r'[\\/]')).last;
    return FrostCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: MijiColors.mint),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: MijiColors.ink,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                    _videoFromCamera
                        ? '手机录制，时长 ${_formatDuration(_elapsed)}'
                        : '来自相册，将自动识别语音标记',
                    style: const TextStyle(
                        color: MijiColors.subText, fontSize: 12)),
              ],
            ),
          ),
          IconButton(
            onPressed: _recording
                ? null
                : () => setState(() {
                      _videoPath = null;
                      _markers.clear();
                      _job = null;
                      _jobId = null;
                    }),
            icon: const Icon(Icons.delete_outline_rounded,
                color: MijiColors.subText),
          ),
        ],
      ),
    );
  }

  Widget _buildJobCard() {
    final status = _job!['status']?.toString() ?? '';
    final progress = (_job!['progress'] as num?)?.toInt() ?? 0;
    final message = (_job!['message'] ?? '').toString();
    final color = status == 'succeeded'
        ? MijiColors.mint
        : status == 'failed'
            ? MijiColors.coral
            : status == 'cancelled'
                ? Colors.grey
                : MijiColors.blue;
    final canCancel = _jobId != null &&
        (status == 'queued' || status == 'running') &&
        !_cancelling;
    return FrostCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.settings_suggest_rounded, color: color),
              const SizedBox(width: 8),
              Text('重建任务：${_jobStatusText(status)}',
                  style: const TextStyle(
                      color: MijiColors.ink,
                      fontWeight: FontWeight.w900)),
              const Spacer(),
              if (canCancel || _cancelling) ...[
                SizedBox(
                  height: 32,
                  child: OutlinedButton.icon(
                    onPressed: canCancel ? _cancelJob : null,
                    icon: const Icon(Icons.cancel_outlined, size: 16),
                    label: Text(_cancelling ? '取消中...' : '取消任务'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MijiColors.coral,
                      side: BorderSide(
                          color: MijiColors.coral.withOpacity(.5)),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text('$progress%',
                  style: TextStyle(
                      color: color, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: progress / 100,
              minHeight: 8,
              backgroundColor: MijiColors.blue.withOpacity(.12),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          if (message.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(message,
                style: const TextStyle(
                    color: MijiColors.subText, fontSize: 12)),
          ],
          if (_jobId != null) ...[
            const SizedBox(height: 6),
            Text('任务编号：$_jobId',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: MijiColors.subText, fontSize: 11)),
          ],
        ],
      ),
    );
  }

  /// 补拍模式横幅：说明本次上传是追加合并，并给出补拍要点。
  Widget _buildSupplementBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MijiColors.blue.withOpacity(.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MijiColors.blue.withOpacity(.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.add_road_rounded,
                  color: MijiColors.blue, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('补拍模式：只追加，不覆盖',
                    style: TextStyle(
                        color: MijiColors.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w900)),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _supplementMode = false;
                  _supplementTargets = const [];
                }),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('退出补拍'),
              ),
            ],
          ),
          const Text(
            '本次重建会按「同名标记点」对齐后合并进本层已有路网，原有走廊、房间不会被删除。',
            style: TextStyle(color: MijiColors.subText, fontSize: 11, height: 1.45),
          ),
          if (_supplementTargets.isNotEmpty) ...[
            const SizedBox(height: 6),
            ..._supplementTargets.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.place_outlined,
                        size: 13, color: MijiColors.blue),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(item,
                          style: const TextStyle(
                              color: MijiColors.text,
                              fontSize: 11,
                              height: 1.4)),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 6),
          const Text(
            '开始录制后，先走到地图里已命名的地点（如主楼梯、大门），在那里打一个同名标记，'
            '后端才能把新片段对齐到原图；只有 1 个同名点也能对齐，但建议打 2 个。',
            style: TextStyle(color: MijiColors.subText, fontSize: 11, height: 1.45),
          ),
        ],
      ),
    );
  }

  /// 从诊断结果进入补拍模式：本次上传按同名锚点合并，不覆盖已有路网。
  void _startSupplement(List<String> suggestions) {
    final floorLabel = (_quality?['floorLabel'] ?? '').toString();
    setState(() {
      _supplementMode = true;
      _supplementTargets = suggestions.take(2).toList();
    });
    _showSnack(
      '已开启补拍模式${floorLabel.isEmpty ? '' : '：$floorLabel'}，'
      '上传后追加到已有路网',
    );
  }

  Widget _buildQualityCard() {
    if (_quality == null) {
      if (_qualityLoading) {
        return FrostCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: const [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('正在诊断建图质量…',
                  style: TextStyle(color: MijiColors.subText, fontSize: 12)),
            ],
          ),
        );
      }
      return FrostCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.fact_check_rounded,
                    color: MijiColors.blue, size: 20),
                const SizedBox(width: 8),
                const Text('建图质量诊断',
                    style: TextStyle(
                        color: MijiColors.ink,
                        fontWeight: FontWeight.w900)),
                const Spacer(),
                if (_floorId != null)
                  TextButton(
                    onPressed: () => _loadQuality(ai: false),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('开始诊断'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _floorId == null
                  ? '先在上方选择建筑与楼层，再诊断该层的路网质量。'
                  : '查看该楼层的连通率、闭环、断头路与点云密度，并按建议补拍。'
                      '点「开始诊断」只算指标，出结果后可再点「AI 诊断」。',
              style: const TextStyle(
                  color: MijiColors.subText, fontSize: 11, height: 1.45),
            ),
            if (_qualityError != null) ...[
              const SizedBox(height: 6),
              Text(_qualityError!,
                  style: const TextStyle(
                      color: MijiColors.coral, fontSize: 11)),
            ],
          ],
        ),
      );
    }

    final data = _quality!;
    final score = (data['score'] as num?)?.toInt() ?? 0;
    final grade = (data['grade'] ?? '').toString();
    final diagnosis = (data['diagnosis'] ?? '').toString();
    final source = (data['source'] ?? 'rule').toString();
    final metrics = data['metrics'] is Map
        ? Map<String, dynamic>.from(data['metrics'] as Map)
        : <String, dynamic>{};
    final issues = (data['issues'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .toList();
    final suggestions = (data['suggestions'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .toList();

    final coverage = (metrics['largestComponentRatio'] as num?)?.toDouble();
    final cycles = (metrics['cycles'] as num?)?.toInt();
    final deadEnds = (metrics['deadEndCount'] as num?)?.toInt();
    final density = (metrics['density'] as num?)?.toDouble();
    final namedRatio = (metrics['namedRatio'] as num?)?.toDouble();

    final color = score >= 85
        ? MijiColors.mint
        : score >= 70
            ? MijiColors.blue
            : score >= 55
                ? const Color(0xFFE8A33D)
                : MijiColors.coral;
    final delta = _qualityBeforeScore != null && _qualityBeforeScore != score
        ? score - _qualityBeforeScore!
        : null;

    return FrostCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.fact_check_rounded, color: color),
              const SizedBox(width: 8),
              // 标题让位给分数：标题过长时省略标题，分数永远完整可见
              const Expanded(
                child: Text('建图质量诊断',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: MijiColors.ink, fontWeight: FontWeight.w900)),
              ),
              if (_qualityLoading) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
              if (source == 'ai') ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: MijiColors.purple.withOpacity(.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('AI',
                      style: TextStyle(
                          color: MijiColors.purple,
                          fontSize: 10,
                          fontWeight: FontWeight.w700)),
                ),
              ],
              const SizedBox(width: 8),
              Text('$score 分 · $grade',
                  style: TextStyle(color: color, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (delta != null && delta != 0)
                _qualityChip('较上次 ${delta > 0 ? '+' : ''}$delta'),
              if (coverage != null)
                _qualityChip('连通 ${(coverage * 100).round()}%'),
              if (cycles != null) _qualityChip('闭环 $cycles 处'),
              if (deadEnds != null) _qualityChip('断头路 $deadEnds'),
              if (density != null)
                _qualityChip('点云 ${(density / 1000).round()} 千点/㎡'),
              if (namedRatio != null)
                _qualityChip('命名 ${(namedRatio * 100).round()}%'),
            ],
          ),
          if (diagnosis.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: color.withOpacity(.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                diagnosis,
                style: const TextStyle(
                    color: MijiColors.text, fontSize: 12.5, height: 1.5),
              ),
            ),
          ],
          if (issues.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...issues.take(3).map(
                  (issue) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            size: 14, color: MijiColors.coral),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(issue,
                              style: const TextStyle(
                                  color: MijiColors.text,
                                  fontSize: 12,
                                  height: 1.4)),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 4),
            ...suggestions.take(2).map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.tips_and_updates_outlined,
                            size: 14, color: MijiColors.blue),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(item,
                              style: const TextStyle(
                                  color: MijiColors.subText,
                                  fontSize: 12,
                                  height: 1.4)),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            runSpacing: 2,
            children: [
              TextButton.icon(
                onPressed: _qualityLoading
                    ? null
                    : () => _startSupplement(suggestions),
                icon: const Icon(Icons.add_road_rounded, size: 18),
                label: const Text('去补拍'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton.icon(
                onPressed:
                    _qualityLoading ? null : () => _loadQuality(ai: false),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重新计算'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                onPressed:
                    _qualityLoading ? null : () => _loadQuality(ai: true),
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('AI 诊断'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: MijiColors.blue,
                  side: BorderSide(color: MijiColors.blue.withOpacity(.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  textStyle: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _qualityChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: MijiColors.blue.withOpacity(.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text,
          style: const TextStyle(
              color: MijiColors.blue,
              fontSize: 11,
              fontWeight: FontWeight.w700)),
    );
  }

  Widget _buildErrorCard(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: MijiColors.coral.withOpacity(.10),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(message,
          style: const TextStyle(color: MijiColors.coral, fontSize: 12)),
    );
  }

  String _jobStatusText(String status) {
    switch (status) {
      case 'queued':
        return '排队中';
      case 'running':
        return '处理中';
      case 'succeeded':
        return '已完成';
      case 'failed':
        return '失败';
      case 'cancelled':
        return '已取消';
      default:
        return '未知状态';
    }
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _formatSeconds(double seconds) {
    final total = seconds.round();
    final minutes = (total ~/ 60).toString().padLeft(2, '0');
    final rest = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$rest';
  }
}

class _RoundAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _RoundAction({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.82),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
                color: MijiColors.blue.withOpacity(.15),
                blurRadius: 14,
                offset: const Offset(0, 7)),
          ],
        ),
        child: Icon(icon, color: MijiColors.ink, size: 22),
      ),
    );
  }
}
