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
  final ValueChanged<GraphNode>? onNodeTap;
  final ValueChanged<Offset>? onEmptyTap;

  const RouteCanvas({
    super.key,
    required this.graph,
    this.routeNodeIds = const [],
    this.startNodeId,
    this.endNodeId,
    this.selectedNodeId,
    this.onNodeTap,
    this.onEmptyTap,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final transform = CanvasTransform.compute(size, graph.nodes);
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
          child: CustomPaint(
            size: size,
            painter: _GraphPainter(
              graph: graph,
              transform: transform,
              routeNodeIds: routeNodeIds,
              startNodeId: startNodeId,
              endNodeId: endNodeId,
              selectedNodeId: selectedNodeId,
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

  static CanvasTransform compute(Size size, List<GraphNode> nodes,
      {double padding = 28}) {
    if (nodes.isEmpty) {
      return const CanvasTransform(scale: 1, offsetX: 0, offsetY: 0);
    }
    double minX = nodes.first.x, maxX = nodes.first.x;
    double minY = nodes.first.y, maxY = nodes.first.y;
    for (final node in nodes) {
      minX = math.min(minX, node.x);
      maxX = math.max(maxX, node.x);
      minY = math.min(minY, node.y);
      maxY = math.max(maxY, node.y);
    }
    final width = math.max(maxX - minX, 0.5);
    final height = math.max(maxY - minY, 0.5);
    final availableWidth = math.max(size.width - padding * 2, 40);
    final availableHeight = math.max(size.height - padding * 2, 40);
    final scale = math.min(availableWidth / width, availableHeight / height);
    final offsetX = (size.width - width * scale) / 2 - minX * scale;
    final offsetY = (size.height - height * scale) / 2 - minY * scale;
    return CanvasTransform(scale: scale, offsetX: offsetX, offsetY: offsetY);
  }

  Offset toScreen(GraphNode node) =>
      Offset(offsetX + node.x * scale, offsetY + node.y * scale);

  Offset toGraph(Offset screen) =>
      Offset((screen.dx - offsetX) / scale, (screen.dy - offsetY) / scale);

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

  _GraphPainter({
    required this.graph,
    required this.transform,
    required this.routeNodeIds,
    required this.startNodeId,
    required this.endNodeId,
    this.selectedNodeId,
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

    final nodeById = {for (final node in graph.nodes) node.id: node};

    final edgePaint = Paint()
      ..color = const Color(0xFFB8CCE6)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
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
      canvas.drawLine(transform.toScreen(from), transform.toScreen(to), paint);
    }

    final routeNodes = routeNodeIds
        .map((id) => nodeById[id])
        .whereType<GraphNode>()
        .toList();
    if (routeNodes.length > 1) {
      final path = Path()..moveTo(transform.toScreen(routeNodes.first).dx,
          transform.toScreen(routeNodes.first).dy);
      for (final node in routeNodes.skip(1)) {
        final point = transform.toScreen(node);
        path.lineTo(point.dx, point.dy);
      }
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
      final radius = isStart || isEnd ? 9.0 : 5.0;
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
      if (node.name.isNotEmpty && (isStart || isEnd || node.type != 'corridor')) {
        _drawLabel(canvas, center, node.name, isStart || isEnd);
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
