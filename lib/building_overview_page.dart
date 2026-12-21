import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'models/graph_models.dart';
import 'services/api_service.dart';
import 'services/local_store.dart';
import 'miji_visual_system.dart';

/// 楼层立体总览：把各楼层路网按等轴测投影上下叠放，
/// 同一楼梯在各楼层的同名标记点之间用紫色连线纵向串成一串。
/// 支持单指拖动旋转/俯仰、双指捏合缩放与平移。
class BuildingOverviewPage extends StatefulWidget {
  final String buildingId;
  final String buildingName;

  const BuildingOverviewPage({
    super.key,
    required this.buildingId,
    required this.buildingName,
  });

  @override
  State<BuildingOverviewPage> createState() => _BuildingOverviewPageState();
}

class _BuildingOverviewPageState extends State<BuildingOverviewPage> {
  FloorGraph? _graph;
  bool _loading = true;
  String? _error;

  double _angle = 0; // 绕竖直轴旋转（弧度）
  double _tilt = 1; // 俯仰：越大层平面越"平躺"
  double _zoom = 1;
  Offset _pan = Offset.zero;
  double _startZoom = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    // 离线：直接读本地缓存的整栋路网，无需等待网络超时。
    if (!await LocalStore().ensureConnectivity()) {
      final cached = await LocalStore().buildingGraphJson(widget.buildingId);
      if (!mounted) return;
      setState(() {
        if (cached != null) {
          _graph = FloorGraph.fromJson(cached);
        } else {
          _error = '当前离线且本地没有缓存，请联网时打开一次本页';
        }
        _loading = false;
      });
      return;
    }
    try {
      final json = await ApiService.getBuildingGraphJson(widget.buildingId);
      await LocalStore().saveBuildingGraphJson(widget.buildingId, json);
      if (!mounted) return;
      setState(() {
        _graph = FloorGraph.fromJson(json);
        _loading = false;
      });
    } catch (e) {
      final cached = await LocalStore().buildingGraphJson(widget.buildingId);
      if (!mounted) return;
      setState(() {
        if (cached != null) {
          _graph = FloorGraph.fromJson(cached);
        } else {
          _error = e.toString();
        }
        _loading = false;
      });
    }
  }

  void _resetView() {
    setState(() {
      _angle = 0;
      _tilt = 1;
      _zoom = 1;
      _pan = Offset.zero;
    });
  }

  /// 去掉多余的小数 0，让比例/层高显示更干净。
  static String _fmt(double value) {
    final text = value.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// 尺度标定：SLAM3R 的重建尺度没有绝对单位，用「同层两点 + 实测距离」
  /// 换算出 真实米 / 重建单位 的比例，并重算全楼边距离。
  Future<void> _openCalibration() async {
    final graph = _graph;
    if (graph == null || graph.nodes.isEmpty) return;
    final current = graph.calibration;
    final byLevel = <int, List<GraphNode>>{};
    for (final node in graph.nodes) {
      byLevel.putIfAbsent(node.level, () => []).add(node);
    }
    final levels = byLevel.keys.where((l) => byLevel[l]!.length >= 2).toList()
      ..sort();

    final heightController =
        TextEditingController(text: _fmt(current.floorHeightM));
    final distanceController = TextEditingController();
    int? level = levels.isEmpty ? null : levels.first;
    String? fromId;
    String? toId;
    String? error;
    var saving = false;

    final updated = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final nodes = level == null ? const <GraphNode>[] : byLevel[level]!;

            Future<void> save({bool reset = false}) async {
              if (saving) return;
              final height =
                  reset ? 3.0 : double.tryParse(heightController.text.trim());
              if (height == null || height < 1.5 || height > 20) {
                setDialogState(() => error = '层高需在 1.5–20 米之间');
                return;
              }
              final rawDistance = distanceController.text.trim();
              final realDistance = reset ? null : double.tryParse(rawDistance);
              final twoPoint =
                  !reset && fromId != null && toId != null && realDistance != null;
              if (!reset && fromId != null && toId != null && fromId == toId) {
                setDialogState(() => error = '两个标定点不能相同');
                return;
              }
              if (!reset &&
                  !twoPoint &&
                  (fromId != null || toId != null || rawDistance.isNotEmpty)) {
                setDialogState(() => error = '两点标定需选好同层两个点并填写实际距离');
                return;
              }
              if (!reset &&
                  !twoPoint &&
                  (height - current.floorHeightM).abs() < 1e-6) {
                setDialogState(() => error = '层高没有变化，请填写两点标定或修改层高');
                return;
              }
              setDialogState(() {
                saving = true;
                error = null;
              });
              try {
                final count = await ApiService.saveCalibration(
                  widget.buildingId,
                  floorHeightM: height,
                  scaleFactor: reset ? 1.0 : null,
                  fromNodeId: twoPoint ? fromId : null,
                  toNodeId: twoPoint ? toId : null,
                  realDistanceM: twoPoint ? realDistance : null,
                );
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop(count);
              } catch (e) {
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  saving = false;
                  error = e.toString();
                });
              }
            }

            return AlertDialog(
              title: const Text('尺度标定'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '当前比例 ${_fmt(current.scaleFactor)}（真实米 / 重建单位），'
                      '层高 ${_fmt(current.floorHeightM)} 米。重建模型没有绝对单位，'
                      '标定后全楼边距离与导航里程会一起重算。',
                      style: const TextStyle(
                          fontSize: 12, color: MijiColors.subText),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: heightController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(
                        labelText: '实际层高（米）',
                        helperText: '用于跨层楼梯边的距离，常见 2.8–4.5 米',
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('两点标定（推荐）',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    if (levels.isEmpty)
                      const Text('本楼还没有同层两个以上标记点，暂时只能修改层高',
                          style: TextStyle(
                              fontSize: 12, color: MijiColors.coral))
                    else ...[
                      DropdownButtonFormField<int>(
                        value: level,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: '所在楼层'),
                        items: [
                          for (final item in levels)
                            DropdownMenuItem(
                                value: item, child: Text('$item 层')),
                        ],
                        onChanged: (value) => setDialogState(() {
                          level = value;
                          fromId = null;
                          toId = null;
                        }),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: fromId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: '标定点 A'),
                        items: [
                          for (final node in nodes)
                            DropdownMenuItem(
                                value: node.id, child: Text(_nodeLabel(node))),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => fromId = value),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: toId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: '标定点 B'),
                        items: [
                          for (final node in nodes)
                            DropdownMenuItem(
                                value: node.id, child: Text(_nodeLabel(node))),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => toId = value),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: distanceController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'A 到 B 的实际距离（米）',
                          helperText: '用卷尺或已知尺寸量取，例如走廊两端相距 8.5 米',
                        ),
                      ),
                    ],
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(error!,
                            style: const TextStyle(
                                fontSize: 12, color: MijiColors.coral)),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: saving ? null : () => save(reset: true),
                  child: const Text('恢复默认'),
                ),
                FilledButton(
                  onPressed: saving ? null : () => save(),
                  child: Text(saving ? '保存中…' : '保存'),
                ),
              ],
            );
          },
        );
      },
    );

    heightController.dispose();
    distanceController.dispose();
    if (updated == null || !mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('尺度标定已保存，重算 $updated 条边')),
    );
  }

  String _nodeLabel(GraphNode node) {
    final name = node.name.trim();
    final type = switch (node.type) {
      'stairs' => '楼梯',
      'door' => '门',
      'floor' => '空地',
      _ => '通道',
    };
    return name.isEmpty ? '$type ${node.id}' : '$name（$type）';
  }

  /// 说明各楼层是按什么依据对齐的，避免用户把"未配准"误当成真实位置。
  String _registrationHint(FloorGraph graph) {
    final transforms = graph.floorTransforms;
    if (transforms.length < 2) return '';
    final similarity = transforms.where((t) => t.method == 'similarity').length;
    final translation =
        transforms.where((t) => t.method == 'translation').length;
    // 参考层本身 method=none，不计入未配准。
    final unaligned = transforms.where((t) => t.method == 'none').length - 1;
    if (similarity == 0 && translation == 0 && unaligned <= 0) return '';
    final parts = <String>[];
    if (similarity > 0) parts.add('$similarity 层按多个共同楼梯配准');
    if (translation > 0) parts.add('$translation 层只有 1 个共同楼梯，仅平移对齐');
    if (unaligned > 0) parts.add('$unaligned 层没有共同楼梯，未配准');
    return '楼层配准：${parts.join('；')}';
  }

  void _onScaleStart(ScaleStartDetails details) {
    _startZoom = _zoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    setState(() {
      if (details.pointerCount >= 2) {
        // 双指：捏合缩放 + 拖动平移
        _zoom = (_startZoom * details.scale).clamp(0.4, 5.0).toDouble();
        _pan += details.focalPointDelta;
      } else {
        // 单指：左右旋转，上下调整俯仰
        _angle += details.focalPointDelta.dx * 0.008;
        _tilt = (_tilt + details.focalPointDelta.dy * 0.003)
            .clamp(0.35, 1.6)
            .toDouble();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MijiScaffold(
      title: '楼层立体总览',
      subtitle: widget.buildingName,
      actions: [
        IconButton(
          onPressed: _openCalibration,
          tooltip: '尺度标定',
          icon: const Icon(Icons.straighten_rounded, color: MijiColors.blue),
        ),
        IconButton(
          onPressed: _resetView,
          tooltip: '重置视角',
          icon: const Icon(Icons.restart_alt_rounded,
              color: MijiColors.blue),
        ),
      ],
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: MijiColors.coral, fontSize: 12)),
            const SizedBox(height: 8),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final graph = _graph!;
    if (graph.nodes.isEmpty) {
      return const Center(
        child: Text('本楼还没有路网，请先在各楼层采集建图',
            style: TextStyle(color: MijiColors.subText)),
      );
    }
    final levelCount = graph.nodes.map((n) => n.level).toSet().length;
    final hasStairLinks = graph.edges.any((e) => e.kind == 'stairs');
    final regHint = _registrationHint(graph);
    return Column(
      children: [
        Expanded(
          child: FrostCard(
            padding: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                child: CustomPaint(
                  size: BuildingOverviewPainter.canvasSize(graph),
                  painter: BuildingOverviewPainter(
                    graph,
                    angle: _angle,
                    tilt: _tilt,
                    zoom: _zoom,
                    pan: _pan,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        FrostCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _LegendDot(color: MijiColors.purple, label: '楼梯'),
                  _LegendDot(color: MijiColors.blue, label: '通道/标记点'),
                  _LegendDot(color: MijiColors.mint, label: '区域'),
                  _LegendDot(color: MijiColors.coral, label: '门/障碍物'),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '浅蓝轮廓为该层扫描范围；绿色/红色隆起块为区域/障碍物，蓝色隆起条带为通道；'
                '紫色连线为跨层楼梯：同一楼梯（同一 stair_id）在各楼层的标记点被纵向串成一串',
                style: TextStyle(color: MijiColors.subText, fontSize: 11),
              ),
              const SizedBox(height: 4),
              const Text(
                '单指左右拖动旋转、上下拖动调俯仰；双指捏合缩放、拖动平移；'
                '右上角可重置视角',
                style: TextStyle(color: MijiColors.ink, fontSize: 11),
              ),
              if (regHint.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(regHint,
                      style: const TextStyle(
                          color: MijiColors.subText, fontSize: 11)),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  graph.calibration.isCalibrated
                      ? '尺度标定：1 重建单位 = ${_fmt(graph.calibration.scaleFactor)} 米，'
                          '层高 ${_fmt(graph.calibration.floorHeightM)} 米（右上角直尺图标可重新标定）'
                      : '尺度未标定：重建单位被直接当作米使用，层高按 '
                          '${_fmt(graph.calibration.floorHeightM)} 米计算，'
                          '导航距离可能整体偏大或偏小（右上角直尺图标可标定）',
                  style: TextStyle(
                      color: graph.calibration.isCalibrated
                          ? MijiColors.subText
                          : MijiColors.coral,
                      fontSize: 11),
                ),
              ),
              if (!hasStairLinks && levelCount > 1)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    '还没有跨层楼梯连接：在采集页用「楼层切换」，'
                    '于各楼层打同一部楼梯的同名标记点即可串联',
                    style: TextStyle(color: MijiColors.coral, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label,
            style: const TextStyle(color: MijiColors.text, fontSize: 12)),
      ],
    );
  }
}

class BuildingOverviewPainter extends CustomPainter {
  final FloorGraph graph;
  final double angle;
  final double tilt;
  final double zoom;
  final Offset pan;

  BuildingOverviewPainter(
    this.graph, {
    this.angle = 0,
    this.tilt = 1,
    this.zoom = 1,
    this.pan = Offset.zero,
  });

  static const double _unit = 190; // 层平面边长（屏幕像素）
  static const double _cosA = 0.8660254; // cos30°，等轴测投影
  static const double _sinA = 0.5; // sin30°
  static const double _layerGap = 96; // 层间垂直间距
  static const double _pathHalfWidth = 5; // 隆起通道的半宽（屏幕像素）
  static const double _pathH = 8; // 通道隆起高度（屏幕像素）
  static const double _regionH = 16; // 区域隆起高度（屏幕像素）
  static const double _pad = 56;

  List<int> get _levels {
    final levels = <int>{
      ...graph.nodes.map((n) => n.level),
      ...graph.regions.map((r) => r.level),
      ...graph.floorFootprints.map((f) => f.level),
    }.toList()
      ..sort();
    return levels;
  }

  static Size canvasSize(FloorGraph graph) {
    final levelCount = <int>{
      ...graph.nodes.map((n) => n.level),
      ...graph.regions.map((r) => r.level),
      ...graph.floorFootprints.map((f) => f.level),
    }.length;
    // 预留旋转与最大俯仰（1.6）的空间，内容在绘制时自动居中。
    final width = 2 * _cosA * _unit + _pad * 2 + 90;
    final height = 2 * _sinA * _unit * 1.6 +
        _layerGap * math.max(levelCount - 1, 0) +
        _pad * 2;
    return Size(width, height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final levels = _levels;
    if (levels.isEmpty) return;
    final levelIndex = <int, int>{
      for (var i = 0; i < levels.length; i++) levels[i]: i,
    };
    final nodeById = {for (final n in graph.nodes) n.id: n};

    // 各楼层先按共同楼梯锚点配准到统一建筑坐标系，再参与投影；
    // 没有配准信息的楼层保持原始坐标。
    final floorTransforms = {
      for (final t in graph.floorTransforms) t.floorId: t,
    };
    Offset align(String floorId, double x, double y) {
      final t = floorTransforms[floorId];
      if (t == null) return Offset(x, y);
      return t.apply(Offset(x, y));
    }

    // 全楼统一的归一化范围，让同一楼梯在各层对齐，跨层连线接近竖直。
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;
    for (final n in graph.nodes) {
      final p = align(n.floorId, n.x, n.y);
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    // 区域顶点也纳入统一范围，保证区域不会画出地板外。
    for (final r in graph.regions) {
      for (final point in r.points) {
        final p = align(r.floorId, point.dx, point.dy);
        minX = math.min(minX, p.dx);
        maxX = math.max(maxX, p.dx);
        minY = math.min(minY, p.dy);
        maxY = math.max(maxY, p.dy);
      }
    }
    // 扫描范围轮廓顶点同样纳入。
    for (final fp in graph.floorFootprints) {
      for (final contour in fp.contours) {
        for (final point in contour) {
          final p = align(fp.floorId, point.dx, point.dy);
          minX = math.min(minX, p.dx);
          maxX = math.max(maxX, p.dx);
          minY = math.min(minY, p.dy);
          maxY = math.max(maxY, p.dy);
        }
      }
    }
    final spanX = (maxX - minX).abs() < 1e-6 ? 1.0 : maxX - minX;
    final spanY = (maxY - minY).abs() < 1e-6 ? 1.0 : maxY - minY;

    final ca = math.cos(angle);
    final sa = math.sin(angle);

    // 等轴测投影：先在层平面内绕中心旋转 angle，再按 tilt 压扁/展开。
    Offset projectUV(double u, double v, int idx) {
      final du = u - 0.5;
      final dv = v - 0.5;
      final ru = du * ca - dv * sa;
      final rv = du * sa + dv * ca;
      return Offset(
        (ru - rv) * _cosA * _unit,
        (ru + rv) * _sinA * _unit * tilt - idx * _layerGap,
      );
    }

    Offset project(GraphNode n) {
      final p = align(n.floorId, n.x, n.y);
      final u = (p.dx - minX) / spanX;
      final v = (p.dy - minY) / spanY;
      return projectUV(u, v, levelIndex[n.level] ?? 0);
    }

    /// 区域多边形投影到所属楼层；lifted=true 时抬高为隆起块的顶面。
    List<Offset> projectRegion(GraphRegion r, {bool lifted = false}) {
      final idx = levelIndex[r.level] ?? 0;
      final points = <Offset>[];
      for (final point in r.points) {
        final p = align(r.floorId, point.dx, point.dy);
        points.add(
          projectUV((p.dx - minX) / spanX, (p.dy - minY) / spanY, idx) +
              (lifted ? const Offset(0, -_regionH) : Offset.zero),
        );
      }
      return points;
    }

    // 计算内容包围盒并居中（含通道隆起顶面），保证任意旋转角度都不出画布。
    final projected = <Offset>[
      for (final level in levels) ...[
        projectUV(0, 0, levelIndex[level]!),
        projectUV(1, 0, levelIndex[level]!),
        projectUV(1, 1, levelIndex[level]!),
        projectUV(0, 1, levelIndex[level]!),
      ],
      ...graph.nodes.map(project),
      ...graph.nodes.map((n) => project(n) + const Offset(0, -_pathH)),
      for (final r in graph.regions) ...projectRegion(r, lifted: true),
      for (final fp in graph.floorFootprints)
        for (final contour in fp.contours)
          for (final point in contour)
            projectUV(
                (align(fp.floorId, point.dx, point.dy).dx - minX) / spanX,
                (align(fp.floorId, point.dx, point.dy).dy - minY) / spanY,
                levelIndex[fp.level] ?? 0),
    ];
    var pMinX = double.infinity;
    var pMaxX = double.negativeInfinity;
    var pMinY = double.infinity;
    var pMaxY = double.negativeInfinity;
    for (final p in projected) {
      pMinX = math.min(pMinX, p.dx);
      pMaxX = math.max(pMaxX, p.dx);
      pMinY = math.min(pMinY, p.dy);
      pMaxY = math.max(pMaxY, p.dy);
    }
    final dx = (size.width - (pMaxX - pMinX)) / 2 - pMinX;
    final dy = (size.height - (pMaxY - pMinY)) / 2 - pMinY;

    canvas.save();
    // 缩放/平移以画布中心为基准。
    canvas.translate(size.width / 2 + pan.dx, size.height / 2 + pan.dy);
    canvas.scale(zoom);
    canvas.translate(-size.width / 2, -size.height / 2);
    canvas.translate(dx, dy);

    // 1) 各层地板：白色半透明面 + 平面视图蓝色框架（低层先画，高层后画）。
    for (final level in levels) {
      final idx = levelIndex[level]!;
      final corners = [
        projectUV(0, 0, idx),
        projectUV(1, 0, idx),
        projectUV(1, 1, idx),
        projectUV(0, 1, idx),
      ];
      final path = Path()..addPolygon(corners, true);
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.fill
            ..color = Colors.white.withOpacity(0.66));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = MijiColors.blue.withOpacity(0.5));
      _text(canvas, '$level层', corners[3] + const Offset(-44, -14),
          MijiColors.ink, size: 12, bold: true);
    }

    // 2) 扫描范围轮廓：贴在地板上的浅蓝多边形，
    // 表示该层实际扫描覆盖的形状（与平面画布的背景轮廓一致）。
    for (final fp in graph.floorFootprints) {
      final idx = levelIndex[fp.level];
      if (idx == null) continue;
      for (final contour in fp.contours) {
        if (contour.length < 3) continue;
        final points = [
          for (final point in contour)
            projectUV(
                (align(fp.floorId, point.dx, point.dy).dx - minX) / spanX,
                (align(fp.floorId, point.dx, point.dy).dy - minY) / spanY,
                idx),
        ];
        final path = Path()..addPolygon(points, true);
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.fill
              ..color = MijiColors.blue.withOpacity(0.08));
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = MijiColors.blue.withOpacity(0.55));
      }
    }

    // 3) 区域（房间/障碍物）：画成隆起的多边形块（顶面 + 一圈侧壁），
    // 与平面图中的区域一致，只是在立体总览中抬高成块。
    for (final r in graph.regions) {
      if (r.points.length < 3) continue;
      final base = projectRegion(r);
      final top = projectRegion(r, lifted: true);
      final color =
          r.kind == 'obstacle' ? MijiColors.coral : MijiColors.mint;
      for (var i = 0; i < base.length; i++) {
        final j = (i + 1) % base.length;
        canvas.drawPath(
            Path()..addPolygon([base[i], base[j], top[j], top[i]], true),
            Paint()
              ..style = PaintingStyle.fill
              ..color = color.withOpacity(0.30));
      }
      final topPath = Path()..addPolygon(top, true);
      canvas.drawPath(
          topPath,
          Paint()
            ..style = PaintingStyle.fill
            ..color = color.withOpacity(0.55));
      canvas.drawPath(
          topPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = color.withOpacity(0.9));
      if (r.name.isNotEmpty) {
        final center = top.fold<Offset>(Offset.zero, (sum, p) => sum + p) /
            top.length.toDouble();
        _text(canvas, r.name, center + const Offset(-12, -4), MijiColors.ink,
            size: 10, bold: true);
      }
    }

    // 3) 层内通道：画成隆起的立体条带（亮蓝顶面 + 深蓝侧面），
    // 而不是贴在地板上的细线，多层叠放时也能看清每条走道。
    for (final e in graph.edges) {
      if (e.kind == 'stairs') continue;
      final a = nodeById[e.fromNodeId];
      final b = nodeById[e.toNodeId];
      if (a == null || b == null || a.level != b.level) continue;
      _raisedPath(canvas, project(a), project(b));
    }

    // 3) 节点：楼梯紫色大点并标注名称，门橙色，其余蓝色。
    for (final n in graph.nodes) {
      final p = project(n);
      final isStairs = n.type == 'stairs';
      final color = isStairs
          ? MijiColors.purple
          : n.type == 'door'
              ? MijiColors.coral
              : MijiColors.blue;
      canvas.drawCircle(p, isStairs ? 4.5 : 3.2, Paint()..color = color);
      canvas.drawCircle(
          p,
          isStairs ? 4.5 : 3.2,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = Colors.white);
      if (isStairs && n.name.isNotEmpty) {
        _text(canvas, n.name, p + const Offset(7, -14), MijiColors.purple,
            size: 10, bold: true);
      }
    }

    // 4) 跨层楼梯连线：同一楼梯的同名标记点纵向串联。
    final stairPaint = Paint()
      ..color = MijiColors.purple
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;
    for (final e in graph.edges) {
      if (e.kind != 'stairs') continue;
      final a = nodeById[e.fromNodeId];
      final b = nodeById[e.toNodeId];
      if (a == null || b == null || a.level == b.level) continue;
      final pa = project(a);
      final pb = project(b);
      canvas.drawLine(pa, pb, stairPaint);
      canvas.drawCircle(pa, 3, Paint()..color = MijiColors.purple);
      canvas.drawCircle(pb, 3, Paint()..color = MijiColors.purple);
    }

    canvas.restore();
  }

  /// 把一条通道画成隆起的矮梁：底面在地板上，顶面抬高 _pathH，
  /// 两侧面用较暗的蓝色营造厚度，顶面用亮蓝色标识可走通的走道。
  void _raisedPath(Canvas canvas, Offset pa, Offset pb) {
    final dir = pb - pa;
    final len = dir.distance;
    if (len < 0.5) return;
    final n = Offset(-dir.dy / len, dir.dx / len) * _pathHalfWidth;
    const lift = Offset(0, -_pathH);
    final a1 = pa + n;
    final a2 = pa - n;
    final b1 = pb + n;
    final b2 = pb - n;

    // 两个长侧面（较暗，营造厚度）。
    for (final side in [
      [a1, b1, b1 + lift, a1 + lift],
      [a2, b2, b2 + lift, a2 + lift],
    ]) {
      canvas.drawPath(
          Path()..addPolygon(side, true),
          Paint()
            ..style = PaintingStyle.fill
            ..color = MijiColors.blue.withOpacity(0.45));
    }
    // 顶面（亮蓝，通道最醒目的部分）。
    canvas.drawPath(
        Path()..addPolygon([a1 + lift, b1 + lift, b2 + lift, a2 + lift], true),
        Paint()
          ..style = PaintingStyle.fill
          ..color = MijiColors.blue.withOpacity(0.9));
  }

  void _text(Canvas canvas, String text, Offset at, Color color,
      {double size = 11, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(covariant BuildingOverviewPainter oldDelegate) =>
      oldDelegate.graph != graph ||
      oldDelegate.angle != angle ||
      oldDelegate.tilt != tilt ||
      oldDelegate.zoom != zoom ||
      oldDelegate.pan != pan;
}
