class GraphNode {
  final String id;
  final String floorId;
  final int level;
  final double x;
  final double y;
  final String type;
  final String name;

  const GraphNode({
    required this.id,
    required this.floorId,
    required this.level,
    required this.x,
    required this.y,
    required this.type,
    required this.name,
  });

  factory GraphNode.fromJson(Map<String, dynamic> json) {
    return GraphNode(
      id: json['id'].toString(),
      floorId: json['floorId'].toString(),
      level: (json['level'] as num?)?.toInt() ?? 1,
      x: (json['x'] as num?)?.toDouble() ?? 0,
      y: (json['y'] as num?)?.toDouble() ?? 0,
      type: (json['type'] ?? 'corridor').toString(),
      name: (json['name'] ?? '').toString(),
    );
  }
}

class GraphEdge {
  final String id;
  final String fromNodeId;
  final String toNodeId;
  final double distance;
  final String kind;

  const GraphEdge({
    required this.id,
    required this.fromNodeId,
    required this.toNodeId,
    required this.distance,
    required this.kind,
  });

  factory GraphEdge.fromJson(Map<String, dynamic> json) {
    return GraphEdge(
      id: json['id'].toString(),
      fromNodeId: json['fromNodeId'].toString(),
      toNodeId: json['toNodeId'].toString(),
      distance: (json['distance'] as num?)?.toDouble() ?? 0,
      kind: (json['kind'] ?? 'corridor').toString(),
    );
  }
}

class FloorGraph {
  final List<GraphNode> nodes;
  final List<GraphEdge> edges;

  const FloorGraph({required this.nodes, required this.edges});

  static const empty = FloorGraph(nodes: [], edges: []);

  factory FloorGraph.fromJson(Map<String, dynamic> json) {
    return FloorGraph(
      nodes: (json['nodes'] as List<dynamic>? ?? [])
          .map((e) => GraphNode.fromJson(e as Map<String, dynamic>))
          .toList(),
      edges: (json['edges'] as List<dynamic>? ?? [])
          .map((e) => GraphEdge.fromJson(e as Map<String, dynamic>))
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
