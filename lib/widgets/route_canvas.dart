import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/graph_models.dart';
import '../xunji_visual_system.dart';

class RouteCanvas extends StatelessWidget {
  final FloorGraph graph;
  final List<String> routeNodeIds;
  final String? startNodeId;
  final String? endNodeId;
  final String? selectedNodeId;
  final Offset? currentPosition;
  final double currentConfidence;
  final bool showEdges;
  final bool showCameraPath;
  final bool straightEdges;
  final List<Offset> draftRegion;
  final ValueChanged<GraphNode>? onNodeTap;
  final ValueChanged<Offset>? onEmptyTap;

  const RouteCanvas({
    super.key,
    required this.graph,
    this.routeNodeIds = const [],
    this.startNodeId,
    this.endNodeId,
    this.selectedNodeId,
    this.currentPosition,
    this.currentConfidence = 0.5,
    this.showEdges = true,
    this.showCameraPath = true,
    this.straightEdges = false,
    this.draftRegion = const [],
    this.onNodeTap,
    this.onEmptyTap,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final transform = CanvasTransform.compute(
          size,
          graph.nodes,
          footprint: graph.footprint,
          cameraPath: graph.cameraPath,
        );
        return GestureDetector(
          onTapDown: onNodeTap == null && onEmptyTap == null
              ? null
              : (details) {
                  final node =
                      transform.hitTest(details.localPosition, graph.nodes);
                  if (node != null) {
                    onNodeTap?.call(node);
                  } else {
                    onEmptyTap?.call(transform.toGraph(details.localPosition));
                  }
                },
          child: ClipRect(
            child: CustomPaint(
              size: size,
              painter: _GraphPainter(
                graph: graph,
                transform: transform,
                routeNodeIds: routeNodeIds,
                startNodeId: startNodeId,
                endNodeId: endNodeId,
                selectedNodeId: selectedNodeId,
                currentPosition: currentPosition,
                currentConfidence: currentConfidence,
                showEdges: showEdges,
                showCameraPath: showCameraPath,
                straightEdges: straightEdges,
                draftRegion: draftRegion,
              ),
            ),
          ),
        );
      },
    );
  }
}

class CanvasTransform {
  final double scale;
  final double offsetX;
  final double offsetY;

  const CanvasTransform({
    required this.scale,
    required this.offsetX,
    required this.offsetY,
  });

  static CanvasTransform compute(
    Size size,
    List<GraphNode> nodes, {
    List<List<Offset>> footprint = const [],
    List<Offset> cameraPath = const [],
    double padding = 38,
  }) {
    double minX = double.infinity;
    double maxX = -double.infinity;
    double minY = double.infinity;
    double maxY = -double.infinity;

    void include(double x, double y) {
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
    }

    for (final node in nodes) {
      include(node.x, node.y);
    }
    for (final polygon in footprint) {
      for (final point in polygon) {
        include(point.dx, point.dy);
      }
    }
    for (final point in cameraPath) {
      include(point.dx, point.dy);
    }

    if (!minX.isFinite) {
      return const CanvasTransform(scale: 1, offsetX: 0, offsetY: 0);
    }
    final width = math.max(maxX - minX, 0.5);
    final height = math.max(maxY - minY, 0.5);
    final availableWidth = math.max(size.width - padding * 2, 40);
    final availableHeight = math.max(size.height - padding * 2, 40);
    final scale = math.min(availableWidth / width, availableHeight / height);
    final offsetX = (size.width - width * scale) / 2 - minX * scale;
    // 世界坐标 v 向上，屏幕 y 向下，这里做一次翻转，避免地图上下镜像。
    final offsetY = (size.height - height * scale) / 2 + maxY * scale;
    return CanvasTransform(scale: scale, offsetX: offsetX, offsetY: offsetY);
  }

  Offset toScreen(GraphNode node) => worldToScreen(Offset(node.x, node.y));

  Offset worldToScreen(Offset world) =>
      Offset(offsetX + world.dx * scale, offsetY - world.dy * scale);

  Offset toGraph(Offset screen) =>
      Offset((screen.dx - offsetX) / scale, (offsetY - screen.dy) / scale);

  GraphNode? hitTest(Offset position, List<GraphNode> nodes) {
    GraphNode? best;
    double bestDistance = 24;
    for (final node in nodes) {
      final distance = (toScreen(node) - position).distance;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = node;
      }
    }
    return best;
  }
}

class _GraphPainter extends CustomPainter {
  final FloorGraph graph;
  final CanvasTransform transform;
  final List<String> routeNodeIds;
  final String? startNodeId;
  final String? endNodeId;
  final String? selectedNodeId;
  final Offset? currentPosition;
  final double currentConfidence;
  final bool showEdges;
  final bool showCameraPath;
  final bool straightEdges;
  final List<Offset> draftRegion;

  _GraphPainter({
    required this.graph,
    required this.transform,
    required this.routeNodeIds,
    required this.startNodeId,
    required this.endNodeId,
    this.selectedNodeId,
    this.currentPosition,
    this.currentConfidence = 0.5,
    this.showEdges = true,
    this.showCameraPath = true,
    this.straightEdges = false,
    this.draftRegion = const [],
  });

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()..color = const Color(0xFFF7FBFF);
    canvas.drawRect(Offset.zero & size, background);

    final gridPaint = Paint()
      ..color = const Color(0xFFE3EFFF)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    _drawFootprint(canvas);
    _drawRegions(canvas);
    if (showCameraPath) {
      _drawCameraPath(canvas);
    }
    _drawDraftRegion(canvas);

    final nodeById = {for (final node in graph.nodes) node.id: node};

    final edgePaint = Paint()
      ..color = const Color(0xFFB8CCE6)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    if (showEdges) {
      for (final edge in graph.edges) {
        final from = nodeById[edge.fromNodeId];
        final to = nodeById[edge.toNodeId];
        if (from == null || to == null) continue;
        final paint = edge.kind == 'stairs'
            ? (Paint()
              ..color = XunJiColors.purple.withOpacity(.7)
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round)
            : edgePaint;
        final points = straightEdges || edge.geometry.length <= 1
            ? [Offset(from.x, from.y), Offset(to.x, to.y)]
            : edge.geometry;
        final path = _pathFromWorld(points);
        if (edge.kind == 'marker') {
          _drawDashedPath(canvas, path, paint, dash: 4, gap: 4);
        } else {
          canvas.drawPath(path, paint);
        }
      }
    }

    if (routeNodeIds.length > 1) {
      final path = Path();
      var started = false;
      for (var i = 0; i < routeNodeIds.length - 1; i++) {
        final from = nodeById[routeNodeIds[i]];
        final to = nodeById[routeNodeIds[i + 1]];
        if (from == null || to == null) {
          started = false;
          continue;
        }
        final points = _routeSegment(from, to);
        final first = transform.worldToScreen(points.first);
        if (!started) {
          path.moveTo(first.dx, first.dy);
          started = true;
        } else {
          path.lineTo(first.dx, first.dy);
        }
        for (final point in points.skip(1)) {
          final screen = transform.worldToScreen(point);
          path.lineTo(screen.dx, screen.dy);
        }
      }
      if (started) {
        canvas.drawPath(
          path,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = XunJiColors.blue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    final degree = <String, int>{};
    for (final edge in graph.edges) {
      degree[edge.fromNodeId] = (degree[edge.fromNodeId] ?? 0) + 1;
      degree[edge.toNodeId] = (degree[edge.toNodeId] ?? 0) + 1;
    }

    for (final node in graph.nodes) {
      final center = transform.toScreen(node);
      Color color;
      switch (node.type) {
        case 'door':
          color = XunJiColors.coral;
          break;
        case 'stairs':
          color = XunJiColors.purple;
          break;
        case 'manual':
          color = const Color(0xFFFFC857);
          break;
        default:
          color = XunJiColors.blue;
      }
      final isStart = node.id == startNodeId;
      final isEnd = node.id == endNodeId;
      final isSelected = node.id == selectedNodeId;
      final nodeDegree = degree[node.id] ?? 0;
      final radius = isStart || isEnd
          ? 9.0
          : nodeDegree >= 3
              ? 6.0
              : nodeDegree == 1
                  ? 3.6
                  : 5.0;
      if (isSelected) {
        canvas.drawCircle(
          center,
          radius + 8,
          Paint()
            ..color = XunJiColors.blue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
      canvas.drawCircle(center, radius + 2, Paint()..color = Colors.white);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = isStart
              ? XunJiColors.mint
              : isEnd
                  ? XunJiColors.coral
                  : color,
      );
      if (node.name.isNotEmpty) {
        _drawLabel(canvas, center, node.name, isStart || isEnd);
      }
    }

    _drawCurrentPosition(canvas);
  }

  void _drawRegions(Canvas canvas) {
    for (final region in graph.regions) {
      if (region.points.length < 3) continue;
      final path = _pathFromWorld(region.points)..close();
      final color = switch (region.kind) {
        'room' => XunJiColors.blue,
        'obstacle' => XunJiColors.coral,
        _ => XunJiColors.mint,
      };
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withOpacity(.16)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withOpacity(.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
      if (region.name.isNotEmpty) {
        var sumX = 0.0;
        var sumY = 0.0;
        for (final point in region.points) {
          sumX += point.dx;
          sumY += point.dy;
        }
        final centroid = Offset(
          sumX / region.points.length,
          sumY / region.points.length,
        );
        _drawLabel(
          canvas,
          transform.worldToScreen(centroid),
          region.name,
          false,
        );
      }
    }
  }

  void _drawDraftRegion(Canvas canvas) {
    if (draftRegion.isEmpty) return;
    const color = Color(0xFFFFB74D);
    final path = Path();
    final first = transform.worldToScreen(draftRegion.first);
    path.moveTo(first.dx, first.dy);
    for (final point in draftRegion.skip(1)) {
      final screen = transform.worldToScreen(point);
      path.lineTo(screen.dx, screen.dy);
    }
    _drawDashedPath(
      canvas,
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
      dash: 6,
      gap: 5,
    );
    if (draftRegion.length >= 3) {
      final last = transform.worldToScreen(draftRegion.last);
      final closePath = Path()
        ..moveTo(last.dx, last.dy)
        ..lineTo(first.dx, first.dy);
      _drawDashedPath(
        canvas,
        closePath,
        Paint()
          ..color = color.withOpacity(.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
        dash: 4,
        gap: 4,
      );
    }
    for (final point in draftRegion) {
      final screen = transform.worldToScreen(point);
      canvas.drawCircle(screen, 5, Paint()..color = Colors.white);
      canvas.drawCircle(screen, 3, Paint()..color = color);
    }
  }

  Path _pathFromWorld(List<Offset> points) {
    final path = Path();
    final first = transform.worldToScreen(points.first);
    path.moveTo(first.dx, first.dy);
    for (final point in points.skip(1)) {
      final screen = transform.worldToScreen(point);
      path.lineTo(screen.dx, screen.dy);
    }
    return path;
  }

  List<Offset> _routeSegment(GraphNode from, GraphNode to) {
    for (final edge in graph.edges) {
      final matches =
          (edge.fromNodeId == from.id && edge.toNodeId == to.id) ||
              (edge.fromNodeId == to.id && edge.toNodeId == from.id);
      if (!matches) continue;
      if (edge.geometry.length < 2) break;
      final fromPoint = Offset(from.x, from.y);
      final forward =
          (edge.geometry.first - fromPoint).distance <=
              (edge.geometry.last - fromPoint).distance;
      return forward
          ? edge.geometry
          : edge.geometry.reversed.toList();
    }
    return [Offset(from.x, from.y), Offset(to.x, to.y)];
  }

  void _drawCurrentPosition(Canvas canvas) {
    final position = currentPosition;
    if (position == null) return;
    final center = transform.worldToScreen(position);
    final confidence = currentConfidence.clamp(0.0, 1.0);
    final accuracyMeters =
        (0.7 + (1 - confidence) * 2.0).clamp(0.7, 2.7);
    final radius = accuracyMeters * transform.scale;

    canvas.drawCircle(
      center,
      radius,
      Paint()..color = XunJiColors.blue.withOpacity(.12),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = XunJiColors.blue.withOpacity(.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(center, 11, Paint()..color = Colors.white);
    canvas.drawCircle(center, 8, Paint()..color = XunJiColors.blue);
    canvas.drawCircle(center, 2.8, Paint()..color = Colors.white);
    _drawLabel(canvas, center, '估计位置', true);
  }

  void _drawFootprint(Canvas canvas) {
    if (graph.footprint.isEmpty) return;
    final path = Path();
    var hasPoint = false;
    for (final polygon in graph.footprint) {
      if (polygon.length < 3) continue;
      final first = transform.worldToScreen(polygon.first);
      path.moveTo(first.dx, first.dy);
      for (final point in polygon.skip(1)) {
        final screen = transform.worldToScreen(point);
        path.lineTo(screen.dx, screen.dy);
      }
      path.close();
      hasPoint = true;
    }
    if (!hasPoint) return;
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFDCE8F5).withOpacity(.85)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFA9C3E0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  void _drawCameraPath(Canvas canvas) {
    final points = graph.cameraPath;
    if (points.length < 2) return;
    final path = Path();
    final first = transform.worldToScreen(points.first);
    path.moveTo(first.dx, first.dy);
    for (final point in points.skip(1)) {
      final screen = transform.worldToScreen(point);
      path.lineTo(screen.dx, screen.dy);
    }
    _drawDashedPath(
      canvas,
      path,
      Paint()
        ..color = const Color(0xFFE5534B).withOpacity(.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    double dash = 6,
    double gap = 5,
  }) {
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  void _drawLabel(Canvas canvas, Offset center, String text, bool emphasized) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: emphasized ? XunJiColors.ink : XunJiColors.subText,
          fontSize: 10,
          fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 110);
    painter.paint(canvas, center + const Offset(10, -16));
  }

  @override
  bool shouldRepaint(covariant _GraphPainter oldDelegate) => true;
}

class RouteCanvasLegend extends StatelessWidget {
  final bool showFootprint;
  final bool showCameraPath;
  final bool showCurrentPosition;
  final bool showEdges;
  final bool showRegions;

  const RouteCanvasLegend({
    super.key,
    this.showFootprint = true,
    this.showCameraPath = true,
    this.showCurrentPosition = false,
    this.showEdges = true,
    this.showRegions = false,
  });

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    if (showFootprint) {
      items.add(
        _item(
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: const Color(0xFFDCE8F5),
              border: Border.all(color: const Color(0xFFA9C3E0)),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          '扫描范围',
        ),
      );
    }
    if (showCameraPath) {
      items.add(
        _item(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(
              3,
              (index) => Container(
                width: 3,
                height: 2,
                margin: const EdgeInsets.only(right: 2),
                color: const Color(0xFFE5534B),
              ),
            ),
          ),
          '采集轨迹',
        ),
      );
    }
    if (showRegions) {
      items.add(
        _item(
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: XunJiColors.mint.withOpacity(.2),
              border: Border.all(
                  color: XunJiColors.mint.withOpacity(.7)),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          '标记区域',
        ),
      );
    }
    if (showEdges) {
      items.add(
        _item(
          Container(
            width: 14,
            height: 3,
            decoration: BoxDecoration(
              color: const Color(0xFFB8CCE6),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          '通道（真实路径）',
        ),
      );
    }
    if (showCurrentPosition) {
      items.add(
        _item(
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: XunJiColors.blue,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: [
                BoxShadow(
                  color: XunJiColors.blue.withOpacity(.3),
                  blurRadius: 4,
                ),
              ],
            ),
          ),
          '估计位置',
        ),
      );
    }
    items.add(
      _item(
        Container(
          width: 9,
          height: 9,
          decoration: const BoxDecoration(
            color: XunJiColors.blue,
            shape: BoxShape.circle,
          ),
        ),
        '路口',
      ),
    );
    items.add(
      _item(
        Container(
          width: 5,
          height: 5,
          decoration: const BoxDecoration(
            color: XunJiColors.blue,
            shape: BoxShape.circle,
          ),
        ),
        '端点',
      ),
    );

    // 画布宽度有限，用 FittedBox 保证图例始终单行显示，不换行也不被裁掉。
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 16),
            items[i],
          ],
        ],
      ),
    );
  }

  Widget _item(Widget swatch, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 14, child: Center(child: swatch)),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: XunJiColors.subText,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
