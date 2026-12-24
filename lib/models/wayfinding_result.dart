import 'graph_models.dart';

/// 语义检索命中的目的地：可能是标注节点（source=node），也可能是区域（source=region）。
class WayfindingDestination {
  final String name;
  final String source;
  final int level;
  final String floorName;
  final String? nodeId;
  final double score;

  const WayfindingDestination({
    required this.name,
    required this.source,
    required this.level,
    required this.floorName,
    this.nodeId,
    this.score = 0,
  });

  bool get fromRegion => source == 'region';

  /// 展示用：楼层名已含楼层号时直接用，否则补上楼层号。
  String get floorLabel {
    if (floorName.isEmpty) return '$level 层';
    if (floorName.contains('$level')) return floorName;
    return '$level 层 $floorName';
  }

  factory WayfindingDestination.fromJson(Map<String, dynamic> json) {
    return WayfindingDestination(
      name: (json['name'] ?? '').toString(),
      source: (json['source'] ?? 'node').toString(),
      level: (json['level'] as num?)?.toInt() ?? 1,
      floorName: (json['floorName'] ?? '').toString(),
      nodeId: json['nodeId']?.toString(),
      score: (json['score'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// 自然语言寻路结果：意图解析 + 语义检索 + 路线 + 播报文案。
class WayfindingResult {
  final String query;
  final String destinationText;
  final int? floorHint;
  final bool nearest;

  /// ai 表示大模型解析，rule 表示本地规则兜底。
  final String intentSource;
  final bool matched;
  final WayfindingDestination? destination;
  final List<WayfindingDestination> candidates;
  final RouteResult? route;
  final double? distanceMeters;
  final double? estimateMinutes;
  final String ttsText;
  final String hint;

  const WayfindingResult({
    required this.query,
    this.destinationText = '',
    this.floorHint,
    this.nearest = false,
    this.intentSource = 'rule',
    this.matched = false,
    this.destination,
    this.candidates = const [],
    this.route,
    this.distanceMeters,
    this.estimateMinutes,
    this.ttsText = '',
    this.hint = '',
  });

  factory WayfindingResult.fromJson(Map<String, dynamic> json) {
    final intent = json['intent'] is Map<String, dynamic>
        ? json['intent'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final rawDestination = json['destination'];
    final rawRoute = json['route'];
    return WayfindingResult(
      query: (json['query'] ?? '').toString(),
      destinationText: (intent['destination'] ?? '').toString(),
      floorHint: (intent['floor'] as num?)?.toInt(),
      nearest: intent['nearest'] == true,
      intentSource: (intent['source'] ?? 'rule').toString(),
      matched: json['matched'] == true,
      destination: rawDestination is Map<String, dynamic>
          ? WayfindingDestination.fromJson(rawDestination)
          : null,
      candidates: (json['candidates'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WayfindingDestination.fromJson)
          .toList(),
      route: rawRoute is Map<String, dynamic>
          ? RouteResult.fromJson(rawRoute)
          : null,
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble(),
      estimateMinutes: (json['estimateMinutes'] as num?)?.toDouble(),
      ttsText: (json['ttsText'] ?? '').toString(),
      hint: (json['hint'] ?? '').toString(),
    );
  }
}
