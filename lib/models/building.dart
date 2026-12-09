class Building {
  final String id;
  final String name;
  final String? createdAt;
  final int floorCount;

  const Building({
    required this.id,
    required this.name,
    this.createdAt,
    this.floorCount = 0,
  });

  factory Building.fromJson(Map<String, dynamic> json) {
    return Building(
      id: json['id'].toString(),
      name: (json['name'] ?? '').toString(),
      createdAt: json['createdAt']?.toString(),
      floorCount: (json['floorCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class FloorInfo {
  final String id;
  final String buildingId;
  final int level;
  final String name;
  final String status;
  final int nodeCount;

  const FloorInfo({
    required this.id,
    required this.buildingId,
    required this.level,
    required this.name,
    required this.status,
    required this.nodeCount,
  });

  factory FloorInfo.fromJson(Map<String, dynamic> json) {
    return FloorInfo(
      id: json['id'].toString(),
      buildingId: json['buildingId'].toString(),
      level: (json['level'] as num?)?.toInt() ?? 1,
      name: (json['name'] ?? '').toString(),
      status: (json['status'] ?? 'empty').toString(),
      nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 0,
    );
  }
}
