import 'dart:ui';

class GraphNode {
  final String id;
  final String floorId;
  final int level;
  final double x;
  final double y;
  final String type;
  final String name;

  /// 同一物理楼梯在各楼层共用这个标识，用于跨层配对；名称只作展示。
  final String? stairId;

  const GraphNode({
    required this.id,
    required this.floorId,
    required this.level,
    required this.x,
    required this.y,
    required this.type,
    required this.name,
    this.stairId,
  });

  factory GraphNode.fromJson(Map<String, dynamic> json) {
    final stairId = (json['stairId'] ?? '').toString().trim();
    return GraphNode(
      id: json['id'].toString(),
      floorId: json['floorId'].toString(),
      level: (json['level'] as num?)?.toInt() ?? 1,
      x: (json['x'] as num?)?.toDouble() ?? 0,
      y: (json['y'] as num?)?.toDouble() ?? 0,
      type: (json['type'] ?? 'corridor').toString(),
      name: (json['name'] ?? '').toString(),
      stairId: stairId.isEmpty ? null : stairId,
    );
  }
}

class GraphEdge {
  final String id;
  final String fromNodeId;
  final String toNodeId;
  final double distance;
  final String kind;

  /// 走廊的真实中心线（世界坐标），没有时前端回退为直线。
  final List<Offset> geometry;

  const GraphEdge({
    required this.id,
    required this.fromNodeId,
    required this.toNodeId,
    required this.distance,
    required this.kind,
    this.geometry = const [],
  });

  factory GraphEdge.fromJson(Map<String, dynamic> json) {
    return GraphEdge(
      id: json['id'].toString(),
      fromNodeId: json['fromNodeId'].toString(),
      toNodeId: json['toNodeId'].toString(),
      distance: (json['distance'] as num?)?.toDouble() ?? 0,
      kind: (json['kind'] ?? 'corridor').toString(),
      geometry: (json['geometry'] as List<dynamic>? ?? [])
          .whereType<List<dynamic>>()
          .map((item) {
            if (item.length < 2) return null;
            final x = item[0];
            final y = item[1];
            if (x is! num || y is! num) return null;
            return Offset(x.toDouble(), y.toDouble());
          })
          .whereType<Offset>()
          .toList(),
    );
  }
}

class GraphRegion {
  final String id;
  final String name;
  final String kind;
  final List<Offset> points;

  /// 所属楼层（整栋楼立体总览时用于把区域画到对应层）。
  final String floorId;
  final int level;

  const GraphRegion({
    required this.id,
    required this.name,
    this.kind = 'region',
    required this.points,
    this.floorId = '',
    this.level = 0,
  });

  factory GraphRegion.fromJson(Map<String, dynamic> json) {
    final points = <Offset>[];
    for (final item in json['points'] as List<dynamic>? ?? []) {
      if (item is List && item.length >= 2) {
        final x = item[0];
        final y = item[1];
        if (x is num && y is num) {
          points.add(Offset(x.toDouble(), y.toDouble()));
        }
      }
    }
    return GraphRegion(
      id: json['id'].toString(),
      name: (json['name'] ?? '').toString(),
      kind: (json['kind'] ?? 'region').toString(),
      points: points,
      floorId: (json['floorId'] ?? '').toString(),
      level: (json['level'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 某楼层到建筑统一坐标系的二维相似变换：
/// p' = (a·x − b·y + tx, b·x + a·y + ty)。
class FloorTransform {
  final String floorId;
  final int level;
  final double a;
  final double b;
  final double tx;
  final double ty;

  /// 参与估计的共同楼梯数量。
  final int anchors;

  /// 锚点残差均方根（米），越小说明配准越可信。
  final double rms;

  /// similarity（≥2 个锚点）/ translation（1 个锚点）/ none（未配准）。
  final String method;

  const FloorTransform({
    required this.floorId,
    required this.level,
    this.a = 1,
    this.b = 0,
    this.tx = 0,
    this.ty = 0,
    this.anchors = 0,
    this.rms = 0,
    this.method = 'none',
  });

  Offset apply(Offset p) =>
      Offset(a * p.dx - b * p.dy + tx, b * p.dx + a * p.dy + ty);

  factory FloorTransform.fromJson(Map<String, dynamic> json) {
    return FloorTransform(
      floorId: (json['floorId'] ?? '').toString(),
      level: (json['level'] as num?)?.toInt() ?? 0,
      a: (json['a'] as num?)?.toDouble() ?? 1,
      b: (json['b'] as num?)?.toDouble() ?? 0,
      tx: (json['tx'] as num?)?.toDouble() ?? 0,
      ty: (json['ty'] as num?)?.toDouble() ?? 0,
      anchors: (json['anchors'] as num?)?.toInt() ?? 0,
      rms: (json['rms'] as num?)?.toDouble() ?? 0,
      method: (json['method'] ?? 'none').toString(),
    );
  }
}

/// 建筑级尺度标定：把 SLAM3R 的重建单位换算成真实米。
class BuildingCalibration {
  /// 真实米 / 重建单位；1.0 表示未标定。
  final double scaleFactor;

  /// 每层实际层高（米），用于跨层楼梯边的距离。
  final double floorHeightM;

  const BuildingCalibration({
    this.scaleFactor = 1.0,
    this.floorHeightM = 3.0,
  });

  bool get isCalibrated => (scaleFactor - 1.0).abs() > 1e-6 ||
      (floorHeightM - 3.0).abs() > 1e-6;

  factory BuildingCalibration.fromJson(Map<String, dynamic> json) {
    return BuildingCalibration(
      scaleFactor: (json['scaleFactor'] as num?)?.toDouble() ?? 1.0,
      floorHeightM: (json['floorHeightM'] as num?)?.toDouble() ?? 3.0,
    );
  }
}

class FloorGraph {
  final List<GraphNode> nodes;
  final List<GraphEdge> edges;
  final List<GraphRegion> regions;

  /// 重建时扫描到的区域轮廓（世界坐标），用于在画布上画路网背景。
  final List<List<Offset>> footprint;

  /// 采集时的相机轨迹（世界坐标）。
  final List<Offset> cameraPath;

  /// 整栋楼立体总览时：各楼层的扫描范围轮廓（带楼层号）。
  final List<FloorFootprint> floorFootprints;

  /// 各楼层到统一建筑坐标系的二维配准变换（按共同楼梯锚点估计）。
  final List<FloorTransform> floorTransforms;

  /// 建筑级尺度标定（仅整栋楼路网接口返回，单层路网为默认值）。
  final BuildingCalibration calibration;

  const FloorGraph({
    required this.nodes,
    required this.edges,
    this.regions = const [],
    this.footprint = const [],
    this.cameraPath = const [],
    this.floorFootprints = const [],
    this.floorTransforms = const [],
    this.calibration = const BuildingCalibration(),
  });

  static const empty = FloorGraph(nodes: [], edges: []);

  factory FloorGraph.fromJson(Map<String, dynamic> json) {
    return FloorGraph(
      nodes: (json['nodes'] as List<dynamic>? ?? [])
          .map((e) => GraphNode.fromJson(e as Map<String, dynamic>))
          .toList(),
      edges: (json['edges'] as List<dynamic>? ?? [])
          .map((e) => GraphEdge.fromJson(e as Map<String, dynamic>))
          .toList(),
      regions: (json['regions'] as List<dynamic>? ?? [])
          .map((e) => GraphRegion.fromJson(e as Map<String, dynamic>))
          .toList(),
      footprint: (json['footprint'] as List<dynamic>? ?? [])
          .whereType<List<dynamic>>()
          .map(_parsePolygon)
          .whereType<List<Offset>>()
          .toList(),
      cameraPath: _parsePoints(json['cameraPath'] as List<dynamic>?),
      floorFootprints: (json['footprints'] as List<dynamic>? ?? [])
          .map((e) => FloorFootprint.fromJson(e as Map<String, dynamic>))
          .toList(),
      floorTransforms: (json['floorTransforms'] as List<dynamic>? ?? [])
          .map((e) => FloorTransform.fromJson(e as Map<String, dynamic>))
          .toList(),
      calibration: json['calibration'] is Map<String, dynamic>
          ? BuildingCalibration.fromJson(
              json['calibration'] as Map<String, dynamic>)
          : const BuildingCalibration(),
    );
  }

  static List<Offset> _parsePoints(List<dynamic>? raw) {
    if (raw == null) return const [];
    final points = <Offset>[];
    for (final item in raw) {
      if (item is List && item.length >= 2) {
        final x = item[0];
        final y = item[1];
        if (x is num && y is num) {
          points.add(Offset(x.toDouble(), y.toDouble()));
        }
      }
    }
    return points;
  }

  static List<Offset>? _parsePolygon(List<dynamic> raw) {
    final points = <Offset>[];
    for (final item in raw) {
      if (item is List && item.length >= 2) {
        final x = item[0];
        final y = item[1];
        if (x is num && y is num) {
          points.add(Offset(x.toDouble(), y.toDouble()));
        }
      }
    }
    return points.length >= 3 ? points : null;
  }
}

/// 某楼层的扫描范围轮廓（整栋楼立体总览用）。
class FloorFootprint {
  final String floorId;
  final int level;
  final List<List<Offset>> contours;

  const FloorFootprint({
    required this.floorId,
    required this.level,
    required this.contours,
  });

  factory FloorFootprint.fromJson(Map<String, dynamic> json) {
    return FloorFootprint(
      floorId: (json['floorId'] ?? '').toString(),
      level: (json['level'] as num?)?.toInt() ?? 0,
      contours: (json['contours'] as List<dynamic>? ?? [])
          .whereType<List<dynamic>>()
          .map(FloorGraph._parsePolygon)
          .whereType<List<Offset>>()
          .toList(),
    );
  }
}

class RouteStep {
  final String instruction;
  final double? distance;

  const RouteStep({required this.instruction, this.distance});

  factory RouteStep.fromJson(Map<String, dynamic> json) {
    return RouteStep(
      instruction: (json['instruction'] ?? '').toString(),
      distance: (json['distance'] as num?)?.toDouble(),
    );
  }
}

class RouteResult {
  final List<String> nodeIds;
  final List<GraphNode> nodes;
  final double distanceMeters;
  final List<RouteStep> steps;

  const RouteResult({
    required this.nodeIds,
    required this.nodes,
    required this.distanceMeters,
    required this.steps,
  });

  factory RouteResult.fromJson(Map<String, dynamic> json) {
    return RouteResult(
      nodeIds: (json['nodeIds'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      nodes: (json['nodes'] as List<dynamic>? ?? [])
          .map((e) => GraphNode.fromJson(e as Map<String, dynamic>))
          .toList(),
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble() ?? 0,
      steps: (json['steps'] as List<dynamic>? ?? [])
          .map((e) => RouteStep.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
