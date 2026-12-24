import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'building_overview_page.dart';
import 'graph_editor_page.dart';
import 'localization_page.dart';
import 'pointcloud_page.dart';
import 'models/building.dart';
import 'models/graph_models.dart';
import 'models/localization_result.dart';
import 'models/wayfinding_result.dart';
import 'services/api_service.dart';
import 'services/history_manager.dart';
import 'services/local_store.dart';
import 'services/offline_router.dart';
import 'services/voice_service.dart';
import 'widgets/route_canvas.dart';
import 'miji_visual_system.dart';

class NavigationPage extends StatefulWidget {
  final VoidCallback? onOpenCapture;
  final bool showBack;
  final String? initialBuildingId;
  final String? initialFloorId;

  const NavigationPage({
    super.key,
    this.onOpenCapture,
    this.showBack = false,
    this.initialBuildingId,
    this.initialFloorId,
  });

  @override
  State<NavigationPage> createState() => NavigationPageState();
}

class NavigationPageState extends State<NavigationPage> {
  bool _buildingsLoading = true;
  String? _buildingsError;
  List<Building> _buildings = [];
  Building? _selectedBuilding;

  bool _floorsLoading = false;
  String? _floorsError;
  List<FloorInfo> _floors = [];
  FloorInfo? _selectedFloor;

  bool _graphLoading = false;
  String? _graphError;
  FloorGraph _graph = FloorGraph.empty;

  /// 本栋楼所有楼层的路网，key=floorId。起终点可跨楼层选择。
  final Map<String, FloorGraph> _floorGraphs = {};

  Map<String, FloorInfo> get _floorById =>
      {for (final f in _floors) f.id: f};

  List<GraphNode> get _allBuildingNodes =>
      [for (final g in _floorGraphs.values) ...g.nodes];

  String? _startNodeId;
  String? _endNodeId;
  RouteResult? _route;
  bool _routeLoading = false;
  bool _routeOffline = false; // 当前路线是否由本地离线计算得出
  String? _routeError;
  LocalizationResult? _localization;
  Future<void>? _buildingsFuture;

  // 自然语言 / 语音寻路
  final TextEditingController _nlInput = TextEditingController();
  bool _nlLoading = false;
  String? _nlError;
  bool _listening = false;
  bool _voiceEnabled = true; // 寻路成功后是否自动播报
  WayfindingResult? _wayfinding;

  @override
  void initState() {
    super.initState();
    VoiceService.onSpeechResult = _handleSpeechResult;
    VoiceService.onSpeechError = _handleSpeechError;
    _buildingsFuture = _loadBuildings();
  }

  @override
  void dispose() {
    VoiceService.onSpeechResult = null;
    VoiceService.onSpeechError = null;
    VoiceService.stopListening();
    _nlInput.dispose();
    super.dispose();
  }

  Future<void> reload() {
    _buildingsFuture = _loadBuildings();
    return _buildingsFuture!;
  }

  /// 从首页地图库或地图库页进入时，直接选中对应建筑。
  Future<void> openBuilding(String buildingId, {String? floorId}) async {
    await (_buildingsFuture ??= _loadBuildings());
    if (!mounted) return;
    Building? target;
    for (final building in _buildings) {
      if (building.id == buildingId) {
        target = building;
        break;
      }
    }
    if (target == null) return;
    await _selectBuilding(target, floorId: floorId);
  }

  Future<void> _loadBuildings() async {
    setState(() {
      _buildingsLoading = true;
      _buildingsError = null;
    });
    try {
      final buildings = await LocalStore().loadBuildings();
      if (!mounted) return;
      await _applyBuildings(buildings);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _buildingsError = e.toString();
        _buildingsLoading = false;
      });
    }
  }

  Future<void> _applyBuildings(List<Building> buildings) async {
    final firstLoad = _selectedBuilding == null;
    Building? target;
    if (firstLoad && widget.initialBuildingId != null) {
      for (final building in buildings) {
        if (building.id == widget.initialBuildingId) {
          target = building;
          break;
        }
      }
    }
    if (target == null) {
      for (final building in buildings) {
        if (building.id == _selectedBuilding?.id) {
          target = building;
          break;
        }
      }
    }
    target ??= buildings.isEmpty ? null : buildings.first;
    setState(() {
      _buildings = buildings;
      _buildingsLoading = false;
    });
    if (target == null) {
      setState(() {
        _selectedBuilding = null;
        _floors = [];
        _selectedFloor = null;
        _graph = FloorGraph.empty;
        _route = null;
        _localization = null;
      });
    } else {
      await _selectBuilding(
        target,
        floorId: firstLoad ? widget.initialFloorId : null,
      );
    }
  }

  Future<void> _selectBuilding(Building building, {String? floorId}) async {
    setState(() {
      _selectedBuilding = building;
      _floors = [];
      _selectedFloor = null;
      _graph = FloorGraph.empty;
      _floorGraphs.clear();
      _startNodeId = null;
      _endNodeId = null;
      _route = null;
      _routeError = null;
      _localization = null;
      _wayfinding = null;
      _nlError = null;
      _nlInput.clear();
    });
    await _loadFloors(building.id, floorId: floorId);
  }

  Future<void> _loadFloors(String buildingId, {String? floorId}) async {
    setState(() {
      _floorsLoading = true;
      _floorsError = null;
    });
    List<FloorInfo> floors;
    try {
      floors = await LocalStore().loadFloors(buildingId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _floorsError = e.toString();
        _floorsLoading = false;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _floors = floors;
      _floorsLoading = false;
    });
    await _loadAllGraphs();
    await _cacheBuildingGraph(buildingId);
    if (!mounted) return;
    FloorInfo? target = floors.isEmpty ? null : floors.first;
    if (floorId != null) {
      for (final floor in floors) {
        if (floor.id == floorId) {
          target = floor;
          break;
        }
      }
    }
    if (target != null) {
      await _selectFloor(target);
    }
  }

  /// 加载本栋楼所有楼层的路网，供跨楼层选择起终点。
  Future<void> _loadAllGraphs() async {
    setState(() {
      _graphLoading = true;
      _graphError = null;
    });
    final graphs = <String, FloorGraph>{};
    var anyOk = false;
    Object? lastErr;
    for (final floor in _floors) {
      try {
        final raw = await LocalStore().loadGraphJson(floor.id);
        if (raw != null) {
          graphs[floor.id] = FloorGraph.fromJson(raw);
          anyOk = true;
        } else {
          graphs[floor.id] = FloorGraph.empty;
        }
      } catch (e) {
        graphs[floor.id] = FloorGraph.empty;
        lastErr = e;
      }
    }
    if (!mounted) return;
    setState(() {
      _floorGraphs
        ..clear()
        ..addAll(graphs);
      final sel = _selectedFloor?.id;
      _graph =
          sel != null ? (graphs[sel] ?? FloorGraph.empty) : FloorGraph.empty;
      _graphLoading = false;
      if (_floors.isNotEmpty && !anyOk) {
        _graphError =
            lastErr?.toString() ?? '没有可用的路网数据（离线时仅显示已缓存的路网）';
      }
    });
  }

  /// 重新加载单个楼层的路网（编辑后刷新），不影响已选的起终点。
  Future<void> _reloadFloorGraph(String floorId) async {
    try {
      final graph = await ApiService.getGraph(floorId);
      if (!mounted) return;
      setState(() {
        _floorGraphs[floorId] = graph;
        if (_selectedFloor?.id == floorId) {
          _graph = graph;
        }
      });
    } catch (_) {}
  }

  /// 切换楼层：保留已选起终点与路线，只切换当前查看的楼层画布。
  Future<void> _selectFloor(FloorInfo floor) async {
    setState(() {
      _selectedFloor = floor;
      _graph = _floorGraphs[floor.id] ?? FloorGraph.empty;
      _routeError = null;
    });
  }

  Future<void> _openGraphEditor() async {
    final floor = _selectedFloor;
    if (floor == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => GraphEditorPage(floor: floor)),
    );
    if (changed == true && mounted) {
      await _reloadFloorGraph(floor.id);
    }
  }

  /// 楼层立体总览：各层叠放，同一楼梯的跨层标记点纵向串联。
  Future<void> _openOverview() async {
    final building = _selectedBuilding;
    if (building == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BuildingOverviewPage(
          buildingId: building.id,
          buildingName: building.name,
        ),
      ),
    );
  }

  void _handleNodeTap(GraphNode node) {    setState(() {
      _route = null;
      _routeError = null;
      _wayfinding = null;
      if (_startNodeId == null || _endNodeId != null) {
        _startNodeId = node.id;
        _endNodeId = null;
      } else if (node.id != _startNodeId) {
        _endNodeId = node.id;
      }
    });
  }

  Future<void> _openLocalization() async {
    final building = _selectedBuilding;
    if (building == null) return;
    final result = await Navigator.of(context).push<LocalizationResult>(
      MaterialPageRoute(
        builder: (_) => LocalizationPage(
          buildingId: building.id,
          buildingName: building.name,
        ),
      ),
    );
    if (result == null || !result.matched || !mounted) return;

    FloorInfo? target;
    for (final floor in _floors) {
      if (floor.id == result.floorId) {
        target = floor;
        break;
      }
    }
    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('定位到的楼层不在当前列表，请刷新后重试')),
      );
      return;
    }
    if (_selectedFloor?.id != target.id) {
      await _selectFloor(target);
    }
    if (!mounted) return;
    setState(() => _localization = result);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已在地图上显示估计位置（置信度 '
          '${(result.confidence * 100).toStringAsFixed(0)}%）',
        ),
      ),
    );
  }

  Future<void> _calculateRoute() async {
    final building = _selectedBuilding;
    final start = _startNodeId;
    final end = _endNodeId;
    if (building == null || start == null || end == null) return;
    if (!await LocalStore().ensureConnectivity()) {
      // 离线：使用本地缓存的整栋路网计算最短路径。
      await _calculateRouteOffline(building.id, start, end);
      return;
    }
    setState(() {
      _routeLoading = true;
      _routeError = null;
    });
    try {
      final route = await ApiService.getRoute(
        buildingId: building.id,
        startNodeId: start,
        endNodeId: end,
      );
      if (!mounted) return;
      setState(() {
        _route = route;
        _routeLoading = false;
        _routeOffline = false;
      });
      await HistoryManager().addHistoryItem(
        type: '室内导航',
        title: '路线计算',
        description:
            '${route.nodes.isEmpty ? '起点' : _nodeLabel(route.nodes.first)} → '
            '${route.nodes.isEmpty ? '终点' : _nodeLabel(route.nodes.last)}，'
            '${route.distanceMeters.toStringAsFixed(1)} 米',
      );
    } catch (e) {
      if (ApiService.isOfflineError(e)) {
        // 请求中途断网：降级为本地离线计算。
        LocalStore().markOffline();
        await _calculateRouteOffline(building.id, start, end);
        return;
      }
      if (!mounted) return;
      setState(() {
        _routeError = e.toString();
        _routeLoading = false;
      });
    }
  }

  /// 离线路径计算：基于本地缓存的整栋路网（含跨层楼梯边），无需服务器。
  Future<void> _calculateRouteOffline(
      String buildingId, String start, String end) async {
    setState(() {
      _routeLoading = true;
      _routeError = null;
    });
    final raw = await LocalStore().buildingGraphJson(buildingId);
    RouteResult? route;
    if (raw != null) {
      route = OfflineRouter.compute(FloorGraph.fromJson(raw), start, end);
    }
    if (!mounted) return;
    setState(() {
      _routeLoading = false;
      _route = route;
      _routeOffline = route != null;
      _routeError = route != null
          ? null
          : raw == null
              ? '当前离线且本地没有该建筑的路网缓存，请联网时打开一次本页后再试'
              : '离线计算：缓存路网中起点与终点不连通（可联网后重新计算）';
    });
    if (route == null) return;
    await HistoryManager().addHistoryItem(
      type: '室内导航',
      title: '路线计算（离线）',
      description:
          '${_nodeLabel(route.nodes.first)} → ${_nodeLabel(route.nodes.last)}，'
          '${route.distanceMeters.toStringAsFixed(1)} 米',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('离线模式：已使用本地缓存路网计算路线')),
    );
  }

  // ---------------- 自然语言 / 语音寻路 ----------------

  /// 寻路起点：优先用已选起点，其次用拍照定位得到的最近节点。
  String? get _wayfindingStart {
    final loc = _localization;
    if (loc != null &&
        loc.matched &&
        loc.buildingId == _selectedBuilding?.id &&
        (loc.nodeId ?? '').isNotEmpty) {
      return loc.nodeId;
    }
    return _startNodeId;
  }

  void _handleSpeechResult(String text, bool isFinal) {
    if (!mounted) return;
    setState(() {
      _nlInput.text = text;
      _nlInput.selection = TextSelection.collapsed(offset: text.length);
      if (isFinal) _listening = false;
    });
    if (isFinal) _submitNaturalLanguage();
  }

  void _handleSpeechError(String message) {
    if (!mounted) return;
    setState(() {
      _listening = false;
      _nlError = message;
    });
  }

  Future<void> _toggleVoiceInput() async {
    if (_listening) {
      await VoiceService.stopListening();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final status = await Permission.microphone.request();
    if (!mounted) return;
    if (!status.isGranted) {
      setState(() => _nlError = '需要麦克风权限才能语音输入');
      return;
    }
    final started = await VoiceService.startListening();
    if (!mounted) return;
    if (!started) {
      setState(() => _nlError = '当前设备没有可用的语音识别，请直接输入文字');
      return;
    }
    setState(() {
      _listening = true;
      _nlError = null;
    });
  }

  /// 在寻路卡片里换建筑：换完立即以新楼为目标，避免一直在同一栋楼里找地点。
  Future<void> _pickWayfindingBuilding() async {
    if (_buildings.isEmpty) {
      await _loadBuildings();
      if (!mounted || _buildings.isEmpty) return;
    }
    final picked = await showModalBottomSheet<Building>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '选择建筑',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: MijiColors.text,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: _buildings
                    .map(
                      (building) => ListTile(
                        title: Text(
                          building.name,
                          style: const TextStyle(
                              fontSize: 14, color: MijiColors.text),
                        ),
                        subtitle: Text(
                          building.floorCount > 0
                              ? '${building.floorCount} 层'
                              : '还没有楼层',
                          style: const TextStyle(
                              fontSize: 12, color: MijiColors.subText),
                        ),
                        trailing: building.id == _selectedBuilding?.id
                            ? const Icon(Icons.check_rounded,
                                color: MijiColors.blue)
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(building),
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await _selectBuilding(picked);
  }

  Future<void> _submitNaturalLanguage() async {
    final text = _nlInput.text.trim();
    final building = _selectedBuilding;
    if (text.isEmpty || _nlLoading || building == null) return;
    if (!await LocalStore().ensureConnectivity()) {
      if (!mounted) return;
      setState(() => _nlError = '离线时不支持自然语言寻路，可手动选择起终点计算');
      return;
    }
    setState(() {
      _nlLoading = true;
      _nlError = null;
    });
    try {
      final result = await ApiService.navigateByText(
        buildingId: building.id,
        query: text,
        startNodeId: _wayfindingStart,
      );
      if (!mounted) return;
      await _applyWayfinding(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _nlError = e.toString();
        _nlLoading = false;
      });
    }
  }

  /// 点候选地点：用它回到寻路流程，相当于用准确名称重新说了一遍。
  Future<void> _navigateToCandidate(WayfindingDestination item) async {
    final name = item.name.trim();
    if (name.isEmpty) return;
    _nlInput.text = name;
    _nlInput.selection = TextSelection.collapsed(offset: name.length);
    setState(() => _nlError = null);
    await _submitNaturalLanguage();
  }

  /// 把寻路结果应用到页面：切到目的地楼层、回填起终点、显示路线并播报。
  Future<void> _applyWayfinding(WayfindingResult result) async {
    final destination = result.destination;
    if (!result.matched || destination == null) {
      setState(() {
        _wayfinding = result;
        _nlLoading = false;
      });
      await _speakTts(result.ttsText);
      return;
    }

    FloorInfo? targetFloor;
    for (final floor in _floors) {
      if (floor.level == destination.level) {
        targetFloor = floor;
        break;
      }
    }
    if (targetFloor != null && _selectedFloor?.id != targetFloor.id) {
      await _selectFloor(targetFloor);
    }
    if (!mounted) return;
    setState(() {
      _wayfinding = result;
      _nlLoading = false;
      _nlError = null;
      _route = result.route;
      _routeOffline = false;
      _routeError = null;
      final nodeIds = result.route?.nodeIds ?? const <String>[];
      if (nodeIds.isNotEmpty) {
        _startNodeId = nodeIds.first;
      }
      final endId = destination.nodeId;
      if (endId != null && endId.isNotEmpty) {
        _endNodeId = endId;
      }
    });

    final route = result.route;
    if (route == null && result.hint.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.hint)),
      );
    }
    if (route != null) {
      await HistoryManager().addHistoryItem(
        type: '室内导航',
        title: '语音/自然语言寻路',
        description: '${result.query} → ${destination.floorLabel} ${destination.name}，'
            '${route.distanceMeters.toStringAsFixed(1)} 米',
      );
    }
    await _speakTts(result.ttsText);
  }

  Future<void> _speakTts(String text, {bool notifyOnFailure = false}) async {
    if (!_voiceEnabled || text.trim().isEmpty) return;
    final spoken = await VoiceService.speak(text);
    if (!spoken && notifyOnFailure && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('系统语音播报不可用，可在系统设置里安装中文语音包')),
      );
    }
  }

  /// 在线时缓存整栋楼路网（含跨层楼梯边），供离线路由与立体总览使用。
  Future<void> _cacheBuildingGraph(String buildingId) async {
    if (!await LocalStore().ensureConnectivity()) return;
    try {
      final raw = await ApiService.getBuildingGraphJson(buildingId);
      await LocalStore().saveBuildingGraphJson(buildingId, raw);
    } catch (_) {
      // 缓存失败不影响在线使用
    }
  }

  String _nodeLabel(GraphNode node) {
    if (node.name.isNotEmpty) {
      return node.name;
    }
    final type = node.type == 'corridor'
        ? '通道'
        : node.type == 'door'
            ? '门'
            : node.type == 'stairs'
                ? '楼梯'
                : '节点';
    final shortId =
        node.id.length > 6 ? node.id.substring(0, 6) : node.id;
    return '$type $shortId';
  }

  /// 下拉框中展示跨层节点时，前缀楼层，如「2层 · 主楼梯」。
  String _nodeFloorLabel(GraphNode node) {
    final floor = _floorById[node.floorId];
    final level = floor != null ? '${floor.level}' : '?';
    return '${level}层 · ${_nodeLabel(node)}';
  }

  @override
  Widget build(BuildContext context) {
    return MijiScaffold(
      title: '室内导航',
      subtitle: '选择楼层与起终点，计算真实路网路线',
      showBack: widget.showBack,
      actions: [
        _RoundAction(
          icon: Icons.refresh_rounded,
          tooltip: '刷新建筑列表',
          onTap: () {
            _loadBuildings();
          },
        ),
      ],
      child: _buildContent(),
    );
  }

  void _openPointCloud() {
    final floor = _selectedFloor;
    if (floor == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择一个楼层')),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PointcloudPage(
          floorId: floor.id,
          floorName: floor.name,
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_buildingsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_buildingsError != null) {
      return _errorCard(_buildingsError!, _loadBuildings);
    }
    if (_buildings.isEmpty) {
      return Center(
        child: FrostCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.map_outlined,
                  size: 64, color: MijiColors.blue),
              const SizedBox(height: 12),
              const Text('还没有建筑地图',
                  style: TextStyle(
                      color: MijiColors.ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              const Text('先在“采集”页新建建筑和楼层，上传视频生成路网',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(color: MijiColors.subText, fontSize: 13)),
              const SizedBox(height: 16),
              MijiPrimaryButton(
                text: '去采集建图',
                icon: Icons.videocam_rounded,
                onPressed: widget.onOpenCapture,
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildBuildingSelector(),
          const SizedBox(height: 14),
          _buildNaturalLanguageCard(),
          const SizedBox(height: 14),
          _buildFloorSelector(),
          const SizedBox(height: 16),
          _buildCanvasCard(),
          const SizedBox(height: 14),
          _buildNodeSelectors(),
          const SizedBox(height: 14),
          MijiPrimaryButton(
            text: _routeLoading ? '正在计算...' : '计算路线',
            icon: _routeLoading ? null : Icons.alt_route_rounded,
            onPressed: (_startNodeId == null || _endNodeId == null || _routeLoading)
                ? null
                : _calculateRoute,
          ),
          if (_routeError != null) ...[
            const SizedBox(height: 12),
            _errorCard(_routeError!, null),
          ],
          if (_route != null) ...[
            const SizedBox(height: 16),
            _buildRouteResult(),
          ],
          const SizedBox(height: 100),
        ],
      ),
    );
  }

  Widget _buildNaturalLanguageCard() {
    final result = _wayfinding;
    return FrostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.record_voice_over_rounded,
                  color: MijiColors.blue, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '语音 / 自然语言寻路',
                  style: TextStyle(
                      color: MijiColors.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w900),
                ),
              ),
              Text(
                _voiceEnabled ? '播报开' : '播报关',
                style: const TextStyle(color: MijiColors.subText, fontSize: 11),
              ),
              Switch(
                value: _voiceEnabled,
                activeColor: MijiColors.blue,
                onChanged: (value) => setState(() => _voiceEnabled = value),
              ),
            ],
          ),
          const Text(
            '说一句“带我去最近的洗手间”“去放射科”，自动识别目的地、算路线并语音播报',
            style: TextStyle(color: MijiColors.subText, fontSize: 11, height: 1.4),
          ),
          // 当前建筑：点一下直接换楼，避免一直在同一栋楼里找地点
          GestureDetector(
            onTap: _pickWayfindingBuilding,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  const Icon(Icons.apartment_rounded,
                      size: 15, color: MijiColors.subText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '当前建筑：${_selectedBuilding?.name ?? '未选择'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: MijiColors.subText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(Icons.expand_more_rounded,
                      size: 15, color: MijiColors.subText),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nlInput,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submitNaturalLanguage(),
                  style: const TextStyle(color: MijiColors.ink, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: '例如：带我去最近的洗手间',
                    hintStyle: const TextStyle(
                        color: MijiColors.subText, fontSize: 13),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white.withOpacity(.9),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: _listening ? '停止聆听' : '语音输入',
                onPressed: _toggleVoiceInput,
                icon: Icon(
                  _listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                  color: _listening ? MijiColors.coral : MijiColors.blue,
                ),
              ),
              IconButton(
                tooltip: '开始寻路',
                onPressed: _nlLoading ? null : _submitNaturalLanguage,
                icon: _nlLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded, color: MijiColors.blue),
              ),
            ],
          ),
          if (_nlLoading)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '正在理解目的地并查询路网…',
                style: TextStyle(color: MijiColors.subText, fontSize: 11),
              ),
            ),
          if (_nlError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _nlError!,
                style: const TextStyle(color: MijiColors.coral, fontSize: 12),
              ),
            ),
          if (result != null) _buildWayfindingSummary(result),
        ],
      ),
    );
  }

  Widget _buildWayfindingSummary(WayfindingResult result) {
    final destination = result.destination;
    if (!result.matched || destination == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result.hint.isEmpty ? '没有找到这个地点' : result.hint,
              style: const TextStyle(color: MijiColors.subText, fontSize: 12),
            ),
            // 没命中时把楼里已命名的地点做成可点候选：点一下即可直接导航
            if (result.candidates.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                '点一下直接导航：',
                style: TextStyle(color: MijiColors.subText, fontSize: 11),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: result.candidates
                    .map(
                      (item) => GestureDetector(
                        onTap: () => _navigateToCandidate(item),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(.92),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: MijiColors.blue.withOpacity(.35)),
                          ),
                          child: Text(
                            '${item.floorLabel} ${item.name}',
                            style: const TextStyle(
                              color: MijiColors.blue,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      );
    }

    final distance = result.distanceMeters;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MijiColors.blue.withOpacity(.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: MijiColors.blue, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${destination.floorLabel} · ${destination.name}'
                  '${destination.fromRegion ? '（区域匹配）' : ''}',
                  style: const TextStyle(
                      color: MijiColors.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w800),
                ),
              ),
              if (result.intentSource == 'ai')
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: MijiColors.purple.withOpacity(.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'AI 解析',
                    style: TextStyle(
                        color: MijiColors.purple,
                        fontSize: 10,
                        fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          if (distance != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '全程约 ${distance.toStringAsFixed(0)} 米'
                '${result.estimateMinutes != null ? ' · 步行约 ${_formatMinutes(result.estimateMinutes!)} 分钟' : ''}',
                style: const TextStyle(color: MijiColors.subText, fontSize: 12),
              ),
            ),
          if (result.hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                result.hint,
                style: const TextStyle(color: MijiColors.subText, fontSize: 11),
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: result.ttsText.isEmpty
                  ? null
                  : () => _speakTts(result.ttsText, notifyOnFailure: true),
              icon: const Icon(Icons.volume_up_rounded, size: 18),
              label: const Text('播报'),
            ),
          ),
        ],
      ),
    );
  }

  String _formatMinutes(double minutes) {
    final value = minutes < 1 ? 1 : minutes.round();
    return '$value';
  }

  Widget _buildBuildingSelector() {
    return FrostCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: _selectedBuilding?.id,
          hint: const Text('选择建筑'),
          items: _buildings
              .map((building) => DropdownMenuItem(
                    value: building.id,
                    child: Text(building.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: MijiColors.ink,
                            fontWeight: FontWeight.w700)),
                  ))
              .toList(),
          onChanged: (id) {
            if (id == null) return;
            final building =
                _buildings.firstWhere((element) => element.id == id);
            _selectBuilding(building);
          },
        ),
      ),
    );
  }

  Widget _buildFloorSelector() {
    if (_floorsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(minHeight: 3),
      );
    }
    if (_floorsError != null) {
      return _errorCard(_floorsError!, () {
        final building = _selectedBuilding;
        if (building != null) _loadFloors(building.id);
      });
    }
    if (_floors.isEmpty) {
      return FrostCard(
        child: Text('该建筑还没有楼层，请先在“采集”页新增楼层',
            style: TextStyle(color: MijiColors.subText)),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _floors.map((floor) {
          final selected = floor.id == _selectedFloor?.id;
          return Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FrostCard(
              radius: 18,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              tint: selected
                  ? MijiColors.blue.withOpacity(.15)
                  : Colors.white.withOpacity(.8),
              onTap: () => _selectFloor(floor),
              child: Text(
                '${floor.level} 层 · ${floor.name}',
                style: TextStyle(
                  color: selected ? MijiColors.blue : MijiColors.ink,
                  fontWeight:
                      selected ? FontWeight.w900 : FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCanvasCard() {
    final floor = _selectedFloor;
    final showPosition =
        _localization != null && _localization!.floorId == floor?.id;
    return FrostCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    floor == null ? '路网预览' : '${floor.name} 路网',
                    style: const TextStyle(
                        color: MijiColors.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton.icon(
                  onPressed:
                      _selectedBuilding == null ? null : _openLocalization,
                  icon: const Icon(Icons.my_location_rounded, size: 18),
                  label: const Text('定位'),
                ),
                TextButton.icon(
                  onPressed: floor == null ? null : _openGraphEditor,
                  icon: const Icon(Icons.edit_road_rounded, size: 18),
                  label: const Text('编辑路网'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: floor == null ? null : _openPointCloud,
                      icon: const Icon(Icons.view_in_ar_rounded, size: 18),
                      label: const Text('点云'),
                    ),
                    TextButton.icon(
                      onPressed:
                          _selectedBuilding == null ? null : _openOverview,
                      icon: const Icon(Icons.layers_rounded, size: 18),
                      label: const Text('3D总览'),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.only(left: 10),
                  child: Text(
                    '点云：当前楼层的三维扫描预览；'
                    '3D总览：全部楼层立体叠加，可旋转缩放，同一楼梯跨层串联',
                    style: TextStyle(color: MijiColors.subText, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 320,
            width: double.infinity,
            child: _buildCanvas(),
          ),
          if (showPosition && _graph.nodes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: MijiColors.blue.withOpacity(.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.my_location_rounded,
                        color: MijiColors.blue, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _localizationSummary(),
                        style: const TextStyle(
                          color: MijiColors.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _clearLocalization,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: MijiColors.subText,
                      tooltip: '清除位置',
                    ),
                  ],
                ),
              ),
            ),
          if (_graph.nodes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: RouteCanvasLegend(
                  showFootprint: _graph.footprint.isNotEmpty,
                  showCameraPath: false,
                  showCurrentPosition: showPosition,
                  showEdges: false,
                  showRegions: _graph.regions.isNotEmpty,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _localizationSummary() {
    final result = _localization;
    if (result == null) return '';
    final parts = <String>['估计位置'];
    if (result.distanceMeters != null) {
      parts.add('距最近节点约 ${result.distanceMeters!.toStringAsFixed(1)} 米');
    }
    parts.add('置信度 ${(result.confidence * 100).toStringAsFixed(0)}%');
    return parts.join(' · ');
  }

  void _clearLocalization() {
    setState(() => _localization = null);
  }

  Widget _buildCanvas() {
    if (_graphLoading) {
      return const ColoredBox(
        color: Color(0xFFF7FBFF),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_graphError != null) {
      return ColoredBox(
        color: const Color(0xFFF7FBFF),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_rounded,
                    color: MijiColors.coral, size: 42),
                const SizedBox(height: 10),
                Text(_graphError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: MijiColors.coral, fontSize: 12)),
                const SizedBox(height: 8),
                TextButton(
                    onPressed: _loadAllGraphs, child: const Text('重试')),
              ],
            ),
          ),
        ),
      );
    }
    if (_graph.nodes.isEmpty) {
      return const ColoredBox(
        color: Color(0xFFF7FBFF),
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.hub_outlined, size: 48, color: MijiColors.blue),
                SizedBox(height: 10),
                Text('该楼层暂无路网数据',
                    style: TextStyle(
                        color: MijiColors.ink,
                        fontWeight: FontWeight.w800)),
                SizedBox(height: 4),
                Text('上传重建视频后会自动生成；也可等待后台处理完成',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: MijiColors.subText, fontSize: 12)),
              ],
            ),
          ),
        ),
      );
    }
    return RouteCanvas(
      graph: _graph,
      // 只高亮当前楼层的路线段；其他楼层段在下方步骤列表里展示。
      routeNodeIds: _route?.nodeIds
              .where((id) => _graph.nodes.any((n) => n.id == id))
              .toList() ??
          const [],
      startNodeId: _startNodeId,
      endNodeId: _endNodeId,
      currentPosition: _localization?.floorId == _selectedFloor?.id
          ? Offset(_localization!.x, _localization!.y)
          : null,
      currentConfidence: _localization?.confidence ?? 0.5,
      showEdges: false,
      showCameraPath: false,
      onNodeTap: _handleNodeTap,
    );
  }

  Widget _buildNodeSelectors() {
    // 列出本栋楼所有楼层的节点，支持跨楼层选择起点/终点。
    final nodes = _allBuildingNodes;
    if (nodes.isEmpty) return const SizedBox.shrink();
    return FrostCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          _buildNodeDropdown(
            label: '起点',
            value: _startNodeId,
            color: MijiColors.mint,
            onChanged: (value) {
              setState(() {
                _startNodeId = value;
                _route = null;
                _routeError = null;
              });
            },
          ),
          const SizedBox(height: 10),
          _buildNodeDropdown(
            label: '终点',
            value: _endNodeId,
            color: MijiColors.coral,
            onChanged: (value) {
              setState(() {
                _endNodeId = value;
                _route = null;
                _routeError = null;
              });
            },
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '共 ${nodes.length} 个节点（跨 ${_floorGraphs.length} 层），'
                  '下拉或点击画布依次选起点、终点',
                  style: const TextStyle(
                      color: MijiColors.subText, fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    _startNodeId = null;
                    _endNodeId = null;
                    _route = null;
                    _routeError = null;
                  });
                },
                child: const Text('清除'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNodeDropdown({
    required String label,
    required String? value,
    required Color color,
    required ValueChanged<String?> onChanged,
  }) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 44,
          child: Text(label,
              style: const TextStyle(
                  color: MijiColors.ink, fontWeight: FontWeight.w800)),
        ),
        Expanded(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: value,
              hint: Text('选择$label',
                  style: const TextStyle(color: MijiColors.subText)),
              items: (_allBuildingNodes.toList()
                    ..sort((a, b) {
                      final la = _floorById[a.floorId]?.level ?? 0;
                      final lb = _floorById[b.floorId]?.level ?? 0;
                      if (la != lb) return la.compareTo(lb);
                      return _nodeLabel(a).compareTo(_nodeLabel(b));
                    }))
                  .map((node) => DropdownMenuItem(
                        value: node.id,
                        child: Text(_nodeFloorLabel(node),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13)),
                      ))
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRouteResult() {
    final route = _route!;
    final firstFloor = route.nodes.isNotEmpty
        ? _floorById[route.nodes.first.floorId]?.level
        : null;
    final lastFloor = route.nodes.isNotEmpty
        ? _floorById[route.nodes.last.floorId]?.level
        : null;
    final crossFloor = firstFloor != null &&
        lastFloor != null &&
        firstFloor != lastFloor;
    return FrostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.route_rounded, color: MijiColors.blue),
              const SizedBox(width: 8),
              Text('路线结果',
                  style: const TextStyle(
                      color: MijiColors.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w900)),
              const Spacer(),
              Text('${route.distanceMeters.toStringAsFixed(1)} 米',
                  style: const TextStyle(
                      color: MijiColors.blue,
                      fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 10),
          if (_routeOffline)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('离线计算：基于本地缓存路网',
                  style: TextStyle(color: MijiColors.blue, fontSize: 11)),
            ),
          if (crossFloor)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: MijiColors.purple.withOpacity(0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.stairs_rounded,
                      color: MijiColors.purple, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '跨楼层路线：$firstFloor 层 → $lastFloor 层，'
                      '切换上方楼层可分别查看各段路线',
                      style: const TextStyle(
                          color: MijiColors.purple,
                          fontSize: 12,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          if (crossFloor) const SizedBox(height: 8),
          ...route.steps.asMap().entries.map((entry) {
            final index = entry.key + 1;
            final step = entry.value;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        color: MijiColors.blue, shape: BoxShape.circle),
                    child: Text('$index',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(step.instruction,
                        style: const TextStyle(
                            color: MijiColors.text,
                            fontSize: 13,
                            height: 1.4)),
                  ),
                  if (step.distance != null)
                    Text('${step.distance!.toStringAsFixed(1)} m',
                        style: const TextStyle(
                            color: MijiColors.subText, fontSize: 12)),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _errorCard(String message, VoidCallback? onRetry) {
    return FrostCard(
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline_rounded,
                  color: MijiColors.coral),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('请求失败',
                    style: TextStyle(
                        color: MijiColors.ink,
                        fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(message,
              style:
                  const TextStyle(color: MijiColors.subText, fontSize: 12)),
          if (onRetry != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                  onPressed: onRetry, child: const Text('重试')),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  const _RoundAction({required this.icon, required this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: GestureDetector(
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
      ),
    );
  }
}
