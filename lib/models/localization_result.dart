class LocalizationResult {
  final bool matched;
  final String reason;
  final String buildingId;
  final String floorId;
  final String floorName;
  final int level;
  final double x;
  final double y;
  final String? nodeId;
  final String nodeName;
  final String nodeType;
  final double? distanceMeters;
  final double confidence;
  final int inliers;
  final int goodMatches;
  final String keyframeUrl;

  const LocalizationResult({
    required this.matched,
    required this.reason,
    required this.buildingId,
    required this.floorId,
    required this.floorName,
    required this.level,
    required this.x,
    required this.y,
    required this.nodeId,
    required this.nodeName,
    required this.nodeType,
    required this.distanceMeters,
    required this.confidence,
    required this.inliers,
    required this.goodMatches,
    required this.keyframeUrl,
  });

  factory LocalizationResult.fromJson(Map<String, dynamic> json) {
    return LocalizationResult(
      matched: json['matched'] == true,
      reason: (json['reason'] ?? '').toString(),
      buildingId: (json['buildingId'] ?? '').toString(),
      floorId: (json['floorId'] ?? '').toString(),
      floorName: (json['floorName'] ?? '').toString(),
      level: (json['level'] as num?)?.toInt() ?? 1,
      x: (json['x'] as num?)?.toDouble() ?? 0,
      y: (json['y'] as num?)?.toDouble() ?? 0,
      nodeId: json['nodeId']?.toString(),
      nodeName: (json['nodeName'] ?? '').toString(),
      nodeType: (json['nodeType'] ?? '').toString(),
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble(),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      inliers: (json['inliers'] as num?)?.toInt() ?? 0,
      goodMatches: (json['goodMatches'] as num?)?.toInt() ?? 0,
      keyframeUrl: (json['keyframeUrl'] ?? '').toString(),
    );
  }
}
