import 'dart:math' as math;

import '../models/graph_models.dart';

/// 离线路由：在本地缓存的整栋楼路网上计算最短路径（Dijkstra）。
///
/// 数据与服务端 /api/route 使用同一份结构：所有楼层的节点 +
/// 带 distance 的无向边（跨层楼梯边 kind='stairs'），
/// 因此离线结果与在线 A* 的最短距离一致，步骤文案风格也保持一致。
class OfflineRouter {
  /// 在整栋楼 [graph] 中计算 startId → endId 的最短路径。
  /// 起点/终点不存在或不连通时返回 null。
  static RouteResult? compute(
      FloorGraph graph, String startId, String endId) {
    final nodes = {for (final n in graph.nodes) n.id: n};
    if (!nodes.containsKey(startId) || !nodes.containsKey(endId)) {
      return null;
    }

    // 邻接表（无向图）；边无权值时按端点距离回退。
    final adjacency = <String, List<MapEntry<String, double>>>{};
    final edgeKinds = <String, String>{};
    final edgeWeights = <String, double>{};
    for (final e in graph.edges) {
      final a = nodes[e.fromNodeId];
      final b = nodes[e.toNodeId];
      if (a == null || b == null) continue;
      var w = e.distance;
      if (w <= 0) {
        w = _segmentDistance(graph, a, b, e.kind);
      }
      adjacency.putIfAbsent(a.id, () => []).add(MapEntry(b.id, w));
      adjacency.putIfAbsent(b.id, () => []).add(MapEntry(a.id, w));
      edgeKinds['${a.id}|${b.id}'] = e.kind;
      edgeKinds['${b.id}|${a.id}'] = e.kind;
      edgeWeights['${a.id}|${b.id}'] = w;
      edgeWeights['${b.id}|${a.id}'] = w;
    }

    final dist = <String, double>{startId: 0};
    final prev = <String, String>{};
    final visited = <String>{};
    while (true) {
      // 节点数较少，线性扫描取最小距离即可。
      String? current;
      var best = double.infinity;
      for (final entry in dist.entries) {
        if (!visited.contains(entry.key) && entry.value < best) {
          best = entry.value;
          current = entry.key;
        }
      }
      if (current == null || current == endId) break;
      visited.add(current);
      for (final next
          in adjacency[current] ?? const <MapEntry<String, double>>[]) {
        final candidate = best + next.value;
        if (candidate < (dist[next.key] ?? double.infinity)) {
          dist[next.key] = candidate;
          prev[next.key] = current;
        }
      }
    }
    if (!dist.containsKey(endId)) return null;

    // 回溯完整路径。
    final ids = <String>[endId];
    var cursor = endId;
    while (cursor != startId) {
      final p = prev[cursor];
      if (p == null) return null;
      ids.insert(0, p);
      cursor = p;
    }
    final pathNodes = ids.map((id) => nodes[id]!).toList();

    // 生成步骤（与在线风格一致：前往 X / 经楼梯前往 N 层 / 到达目的地）。
    final steps = <RouteStep>[];
    for (var i = 0; i + 1 < pathNodes.length; i++) {
      final from = pathNodes[i];
      final to = pathNodes[i + 1];
      final kind = edgeKinds['${from.id}|${to.id}'];
      final segment = edgeWeights['${from.id}|${to.id}'] ??
          _segmentDistance(graph, from, to, kind);
      if (kind == 'stairs' || from.level != to.level) {
        steps.add(RouteStep(
            instruction: '经楼梯前往 ${to.level} 层',
            distance: _round2(segment)));
      } else {
        final name = to.name.isNotEmpty ? to.name : '下一个节点';
        steps.add(
            RouteStep(instruction: '前往 $name', distance: _round2(segment)));
      }
    }
    steps.add(const RouteStep(instruction: '到达目的地'));

    return RouteResult(
      nodeIds: ids,
      nodes: pathNodes,
      distanceMeters: dist[endId]!,
      steps: steps,
    );
  }

  static double _round2(double value) =>
      (value * 100).roundToDouble() / 100;

  static double _segmentDistance(
      FloorGraph graph, GraphNode a, GraphNode b, String? kind) {
    if (kind == 'stairs' || a.level != b.level) {
      return (a.level - b.level).abs() * graph.calibration.floorHeightM;
    }
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    return math.sqrt(dx * dx + dy * dy) * graph.calibration.scaleFactor;
  }
}
