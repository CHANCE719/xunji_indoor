class User {
  final String? id;
  final String username;
  final String email;
  final String? phone;

  // 兼容新版 UI 的可选展示字段。旧后端没有这些字段也不会影响运行。
  final String? name;
  final String? bio;
  final String? avatarUrl;
  final String? createdAt;

  User({
    this.id,
    required this.username,
    required this.email,
    this.phone,
    this.name,
    this.bio,
    this.avatarUrl,
    this.createdAt,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id']?.toString(),
      username: (json['username'] ?? json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      phone: json['phone']?.toString(),
      name: json['name']?.toString(),
      bio: json['bio']?.toString(),
      avatarUrl: (json['avatarUrl'] ?? json['avatar_url'] ?? json['avatar'])?.toString(),
      createdAt: (json['createdAt'] ?? json['created_at'] ?? json['createTime'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'id': id,
      'username': username,
      'email': email,
      'phone': phone,
      if (name != null) 'name': name,
      if (bio != null) 'bio': bio,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
      if (createdAt != null) 'createdAt': createdAt,
    };
  }

  User copyWith({
    String? id,
    String? username,
    String? email,
    String? phone,
    String? name,
    String? bio,
    String? avatarUrl,
    String? createdAt,
  }) {
    return User(
      id: id ?? this.id,
      username: username ?? this.username,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      name: name ?? this.name,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
