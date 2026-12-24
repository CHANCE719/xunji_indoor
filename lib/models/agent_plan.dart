/// 全局 AI 动作计划：一句话经后端理解后得到的结构化动作（白名单）。
///
/// 前端只按 [AgentAction.type] 分发，不执行任何自由文本指令；
/// 写动作（新建建筑/楼层、分享地图）必须先弹确认卡。
class AgentAction {
  final String type;
  final Map<String, dynamic> args;

  const AgentAction({required this.type, this.args = const {}});

  factory AgentAction.fromJson(Map<String, dynamic> json) {
    final rawArgs = json['args'];
    return AgentAction(
      type: (json['type'] ?? '').toString(),
      args: rawArgs is Map<String, dynamic>
          ? rawArgs
          : const <String, dynamic>{},
    );
  }

  static const _writeTypes = {'create_building', 'create_floor', 'share_map'};

  bool get isWrite => _writeTypes.contains(type);

  /// 卡片标题：尽量把参数写进标题，用户一眼知道要做什么。
  String get title {
    switch (type) {
      case 'query_status':
        return _args('building').isEmpty ? '查询账号里的地图' : '查询${_args('building')}的建图进度';
      case 'navigate':
        return '导航到「${_args('query')}」';
      case 'diagnose_quality':
        return _args('floor').isEmpty
            ? '诊断${_args('building')}的建图质量'
            : '诊断${_args('building')} ${_args('floor')} 层的建图质量';
      case 'open_page':
        return '打开${_pageLabel()}';
      case 'create_building':
        return '新建建筑「${_args('name')}」';
      case 'create_floor':
        return '新建 ${_args('level')} 层';
      case 'share_map':
        return '生成${_args('building')}的分享码';
      default:
        return type;
    }
  }

  /// 写动作确认卡上的补充说明，避免用户误触改动数据。
  String get confirmNote {
    switch (type) {
      case 'create_building':
        return '会在当前账号下新建建筑「${_args('name')}」，新建后还需要采集视频上传才会有路网。';
      case 'create_floor':
        return '会在${_args('building')}下新建 ${_args('level')} 层，新建后需要采集上传才能导航。';
      case 'share_map':
        return '会为${_args('building')}生成分享码，拿到码的人可以导入这份地图。';
      default:
        return '';
    }
  }

  String _args(String key) => (args[key] ?? '').toString();

  String _pageLabel() {
    const labels = {
      'assistant': ' AI 助手',
      'navigation': '导航页',
      'capture': '采集页',
      'history': '历史记录',
      'settings': '设置',
      'help': '帮助',
      'profile': '我的',
    };
    return labels[_args('page')] ?? '页面';
  }
}

/// 理解层返回的整体计划。
class AgentPlan {
  final String reply;
  final List<AgentAction> actions;
  final bool requiresConfirm;

  /// llm 表示大模型理解，rule 表示后端规则兜底。
  final String source;
  final String? buildingId;
  final String? buildingName;

  const AgentPlan({
    required this.reply,
    this.actions = const [],
    this.requiresConfirm = false,
    this.source = 'rule',
    this.buildingId,
    this.buildingName,
  });

  factory AgentPlan.fromJson(Map<String, dynamic> json) {
    return AgentPlan(
      reply: (json['reply'] ?? '').toString(),
      actions: (json['actions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentAction.fromJson)
          .toList(),
      requiresConfirm: json['requiresConfirm'] == true,
      source: (json['source'] ?? 'rule').toString(),
      buildingId: json['buildingId']?.toString(),
      buildingName: json['buildingName']?.toString(),
    );
  }
}

/// 单动作执行结果。
class AgentExecutionResult {
  final bool ok;
  final String type;
  final String message;
  final String? error;
  final Map<String, dynamic> data;

  const AgentExecutionResult({
    required this.ok,
    required this.type,
    this.message = '',
    this.error,
    this.data = const {},
  });

  factory AgentExecutionResult.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    return AgentExecutionResult(
      ok: json['ok'] == true,
      type: (json['type'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      error: json['error']?.toString(),
      data: rawData is Map<String, dynamic>
          ? rawData
          : const <String, dynamic>{},
    );
  }

  factory AgentExecutionResult.failure(String type, String error) {
    return AgentExecutionResult(ok: false, type: type, error: error);
  }

  /// 导航动作返回的关键步骤，最多 4 条，用于结果卡展示。
  List<String> get steps {
    final route = data['route'];
    if (route is! Map<String, dynamic>) return const [];
    final rawSteps = route['steps'];
    if (rawSteps is! List) return const [];
    return rawSteps
        .whereType<Map<String, dynamic>>()
        .map((step) => (step['instruction'] ?? '').toString())
        .where((text) => text.isNotEmpty)
        .take(4)
        .toList();
  }

  /// 导航动作是否命中了目的地。
  bool get matched => data['matched'] == true;

  /// 导航未命中时，后端给出的可导航候选地点名。
  List<String> get candidateNames {
    final raw = data['candidates'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map((item) => (item['name'] ?? '').toString())
        .where((name) => name.isNotEmpty)
        .toList();
  }

  /// 分享码等需要用户复制的结果。
  String get shareCode => (data['code'] ?? '').toString();
}
