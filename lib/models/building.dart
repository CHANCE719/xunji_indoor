class Building {
  final String id;
  final String name;
  final String? createdAt;
  final int floorCount;

  /// true = 离线时在本地新建、尚未同步到服务器（id 以 local_ 开头）。
  final bool pending;

  const Building({
    required this.id,
    required this.name,
    this.createdAt,
    this.floorCount = 0,
    this.pending = false,
  });

  factory Building.fromJson(Map<String, dynamic> json) {
    return Building(
      id: json['id'].toString(),
      name: (json['name'] ?? '').toString(),
      createdAt: json['createdAt']?.toString(),
      floorCount: (json['floorCount'] as num?)?.toInt() ?? 0,
      pending: json['pending'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt,
        'floorCount': floorCount,
        'pending': pending,
      };
}

class FloorInfo {
  final String id;
  final String buildingId;
  final int level;
  final String name;
  final String status;
  final int nodeCount;

  /// true = 离线时在本地新建、尚未同步到服务器（id 以 local_ 开头）。
  final bool pending;

  const FloorInfo({
    required this.id,
    required this.buildingId,
    required this.level,
    required this.name,
    required this.status,
    required this.nodeCount,
    this.pending = false,
  });

  factory FloorInfo.fromJson(Map<String, dynamic> json) {
    return FloorInfo(
      id: json['id'].toString(),
      buildingId: json['buildingId'].toString(),
      level: (json['level'] as num?)?.toInt() ?? 1,
      name: (json['name'] ?? '').toString(),
      status: (json['status'] ?? 'empty').toString(),
      nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 0,
      pending: json['pending'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'buildingId': buildingId,
        'level': level,
        'name': name,
        'status': status,
        'nodeCount': nodeCount,
        'pending': pending,
      };
}
