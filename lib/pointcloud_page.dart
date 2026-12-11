import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

import 'services/api_service.dart';

/// 楼层点云 3D 预览：调用后端降采样接口，用透视投影绘制，
/// 支持单指拖动旋转、双指缩放。仅展示，不修改路网数据。
class PointcloudPage extends StatefulWidget {
  final String floorId;
  final String? floorName;

  const PointcloudPage({super.key, required this.floorId, this.floorName});

  @override
  State<PointcloudPage> createState() => _PointcloudPageState();
}

class _PointcloudPageState extends State<PointcloudPage> {
  static const List<Color> palette = [
    Color(0xFF2563EB), // 蓝（低）
    Color(0xFF0EA5E9),
    Color(0xFF10B981),
    Color(0xFF84CC16),
    Color(0xFFEAB308),
    Color(0xFFF97316),
    Color(0xFFEF4444), // 红（中高）
    Color(0xFFA855F7), // 紫（高）
  ];

  bool _loading = true;
  String? _error;
  int _pointCount = 0;

  late Float32List _x;
  late Float32List _y;
  late Float32List _z;
  late double _zMin;
  late double _zRange;
  late double _maxR;

  double _yaw = 0.9;
  double _pitch = 0.35;
  double _zoom = 1.0;
  double _baseZoom = 1.0;
  Offset? _lastFocal;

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
    try {
      final data =
          await ApiService.getPointCloudSample(widget.floorId, maxPoints: 15000);
      final raw = data['points'];
      if (raw is! List || raw.isEmpty) {
        setState(() {
          _loading = false;
          _pointCount = 0;
        });
        return;
      }
      final n = raw.length;
      final x = Float32List(n);
      final y = Float32List(n);
      final z = Float32List(n);
      var minX = 0.0,
          maxX = 0.0,
          minY = 0.0,
          maxY = 0.0,
          minZ = 0.0,
          maxZ = 0.0;
      for (var i = 0; i < n; i++) {
        final row = raw[i];
        if (row is! List || row.length < 3) continue;
        x[i] = (row[0] as num).toDouble();
        y[i] = (row[1] as num).toDouble();
        z[i] = (row[2] as num).toDouble();
        if (i == 0) {
          minX = maxX = x[i];
          minY = maxY = y[i];
          minZ = maxZ = z[i];
        } else {
          if (x[i] < minX) minX = x[i];
          if (x[i] > maxX) maxX = x[i];
          if (y[i] < minY) minY = y[i];
          if (y[i] > maxY) maxY = y[i];
          if (z[i] < minZ) minZ = z[i];
          if (z[i] > maxZ) maxZ = z[i];
        }
      }
      final cx = (minX + maxX) / 2;
      final cy = (minY + maxY) / 2;
      final cz = (minZ + maxZ) / 2;
      for (var i = 0; i < n; i++) {
        x[i] -= cx;
        y[i] -= cy;
        z[i] -= cz;
      }
      final dx = maxX - minX;
      final dy = maxY - minY;
      final dz = maxZ - minZ;
      final maxR = math.sqrt(dx * dx + dy * dy + dz * dz) / 2;
      setState(() {
        _x = x;
        _y = y;
        _z = z;
        _zMin = minZ - cz;
        _zRange = (maxZ - minZ) == 0 ? 1.0 : (maxZ - minZ);
        _maxR = maxR == 0 ? 1.0 : maxR;
        _pointCount = n;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title =
        widget.floorName == null ? '点云预览' : '${widget.floorName} · 点云';
    return Scaffold(
      backgroundColor: const Color(0xFF0B1020),
      appBar: AppBar(
        title: Text(title),
        backgroundColor: const Color(0xFF0B1020),
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          if (_pointCount > 0)
            IconButton(
              tooltip: '重置视角',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => setState(() {
                _yaw = 0.9;
                _pitch = 0.35;
                _zoom = 1.0;
              }),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (_error != null) {
      return _center(
        Text('加载失败：$_error',
            style: const TextStyle(color: Colors.white70)),
      );
    }
    if (_pointCount == 0) {
      return _center(
        const Text('该楼层暂无可预览的点云',
            style: TextStyle(color: Colors.white70)),
      );
    }
    return Column(
      children: [
        Expanded(
          child: SizedBox.expand(
            child: GestureDetector(
              onScaleStart: (details) {
                _baseZoom = _zoom;
                _lastFocal = details.localFocalPoint;
              },
              onScaleUpdate: (details) {
                final focal = details.localFocalPoint;
                if (_lastFocal != null) {
                  final delta = focal - _lastFocal!;
                  setState(() {
                    _yaw += delta.dx * 0.01;
                    _pitch = (_pitch + delta.dy * 0.01).clamp(-1.5, 1.5);
                    _zoom = (_baseZoom * details.scale).clamp(0.3, 5.0);
                  });
                }
                _lastFocal = focal;
              },
              onScaleEnd: (_) => _lastFocal = null,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _PointcloudPainter(
                    x: _x,
                    y: _y,
                    z: _z,
                    zMin: _zMin,
                    zRange: _zRange,
                    maxR: _maxR,
                    yaw: _yaw,
                    pitch: _pitch,
                    zoom: _zoom,
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: const Color(0xFF111827),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                const Icon(Icons.scatter_plot,
                    color: Colors.white70, size: 18),
                const SizedBox(width: 6),
                Text('$_pointCount 个点',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 13)),
                const Spacer(),
                const Text('拖动旋转 · 双指缩放',
                    style: TextStyle(color: Colors.white38, fontSize: 12)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _center(Widget child) =>
      Center(child: Padding(padding: const EdgeInsets.all(24), child: child));
}

class _PointcloudPainter extends CustomPainter {
  final Float32List x;
  final Float32List y;
  final Float32List z;
  final double zMin;
  final double zRange;
  final double maxR;
  final double yaw;
  final double pitch;
  final double zoom;

  _PointcloudPainter({
    required this.x,
    required this.y,
    required this.z,
    required this.zMin,
    required this.zRange,
    required this.maxR,
    required this.yaw,
    required this.pitch,
    required this.zoom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = x.length;
    if (n == 0) return;
    final cosY = math.cos(yaw);
    final sinY = math.sin(yaw);
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);
    final cx = size.width / 2;
    final cy = size.height / 2;
    final focal = math.min(size.width, size.height) * 0.9;
    final dist = maxR * 2.6 / zoom;

    // 按高度分 8 个桶，同色批量绘制，减少 draw 调用次数
    final groups = List<List<Offset>>.generate(8, (_) => <Offset>[]);
    for (var i = 0; i < n; i++) {
      final px = x[i];
      final py = y[i];
      final pz = z[i];
      // 绕 Y 轴偏航
      final x1 = px * cosY + pz * sinY;
      final z1 = -px * sinY + pz * cosY;
      // 绕 X 轴俯仰
      final y2 = py * cosP - z1 * sinP;
      final z2 = py * sinP + z1 * cosP;
      final depth = z2 + dist;
      if (depth <= 0.1) continue;
      final sx = cx + x1 * focal / depth;
      final sy = cy - y2 * focal / depth;
      if (sx < -50 ||
          sx > size.width + 50 ||
          sy < -50 ||
          sy > size.height + 50) {
        continue;
      }
      var t = (z[i] - zMin) / zRange;
      if (t < 0) t = 0;
      if (t > 1) t = 1;
      final bucket = (t * 7).round();
      groups[bucket].add(Offset(sx, sy));
    }
    for (var b = 0; b < 8; b++) {
      final pts = groups[b];
      if (pts.isEmpty) continue;
      canvas.drawPoints(
        PointMode.points,
        pts,
        Paint()
          ..color = _PointcloudPageState.palette[b]
          ..strokeWidth = 1.6
          ..isAntiAlias = false,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PointcloudPainter old) =>
      old.yaw != yaw ||
      old.pitch != pitch ||
      old.zoom != zoom ||
      old.x != x;
}
