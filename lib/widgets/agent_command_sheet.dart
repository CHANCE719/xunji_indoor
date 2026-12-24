import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../miji_visual_system.dart';
import '../models/agent_plan.dart';
import '../models/building.dart';
import '../services/api_service.dart';
import '../services/local_store.dart';
import '../services/user_namespace.dart';
import '../services/voice_service.dart';
import '../user_manager.dart';

enum _ItemStatus { pending, running, done, failed }

/// 单个动作在前端的状态与外框，读动作自动跑，写动作等确认。
class _AgentItem {
  final AgentAction action;
  _ItemStatus status = _ItemStatus.pending;
  AgentExecutionResult? result;
  String? error;

  _AgentItem({required this.action});
}

/// 全局 AI 命令面板：输入或说一句话，后端理解成白名单动作后在这里执行。
///
/// 读动作（查询、导航、诊断）直接执行；写动作（新建、分享）展示确认卡，
/// 用户点「确认执行」才真正改数据。
class AgentCommandSheet extends StatefulWidget {
  /// 当前所在页面，上报给后端作为理解上下文。
  final String page;

  /// 跳页动作交给外层处理（切换底部 Tab 或 push 路由）。
  final ValueChanged<String> onOpenPage;

  const AgentCommandSheet({
    super.key,
    required this.page,
    required this.onOpenPage,
  });

  static Future<void> show(
    BuildContext context, {
    required String page,
    required ValueChanged<String> onOpenPage,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AgentCommandSheet(page: page, onOpenPage: onOpenPage),
    );
  }

  @override
  State<AgentCommandSheet> createState() => _AgentCommandSheetState();
}

class _AgentCommandSheetState extends State<AgentCommandSheet> {
  final TextEditingController _input = TextEditingController();

  bool _busy = false;
  bool _listening = false;

  /// 跳页动作会关闭面板，关闭后不再继续执行后续动作。
  bool _closed = false;
  String? _reply;
  String? _error;
  List<_AgentItem> _items = [];
  List<Building> _buildings = [];

  /// 当前对话所属建筑：面板顶部可切换，选择结果按账号记住。
  Building? _selected;
  String? _buildingId;

  static const String _buildingKey = 'miji_agent_building';

  /// 面板上下文用当前页 + 已选建筑；没选建筑时由后端按账号兜底。
  bool get _offline => LocalStore().isOffline;

  @override
  void initState() {
    super.initState();
    _loadBuildings();
  }

  @override
  void dispose() {
    VoiceService.onSpeechResult = null;
    VoiceService.onSpeechError = null;
    if (_listening) VoiceService.stopListening();
    _input.dispose();
    super.dispose();
  }

  /// 载入建筑列表：优先沿用上次选的建筑，其次选最近有楼层的，避免总是落到某栋空楼。
  Future<void> _loadBuildings() async {
    try {
      final userId =
          Provider.of<UserManager>(context, listen: false).currentUser?.id;
      // 只保留已同步到云端的建筑：本地待同步建筑的 id 后端认不出来
      final buildings = (await LocalStore().loadBuildings(userId: userId))
          .where((building) => !building.pending)
          .toList();
      if (!mounted) return;

      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString(
          '${await cacheNamespace()}_$_buildingKey');

      Building? chosen;
      for (final building in buildings) {
        if (building.id == savedId) {
          chosen = building;
          break;
        }
      }
      if (chosen == null) {
        for (final building in buildings) {
          if (building.floorCount > 0) {
            chosen = building;
            break;
          }
        }
      }
      chosen ??= buildings.isEmpty ? null : buildings.first;

      setState(() {
        _buildings = buildings;
        _selected = chosen;
        _buildingId = chosen?.id;
      });
    } catch (_) {
      // 地图列表拉不到不影响一句话入口，后端会基于账号数据理解
    }
  }

  Building? _findBuilding(String ref) {
    final text = ref.trim();
    if (text.isEmpty) {
      return _buildingId == null ? null : _firstWhereId(_buildingId!);
    }
    final byId = _firstWhereId(text);
    if (byId != null) return byId;
    for (final building in _buildings) {
      if (building.name.trim() == text) return building;
    }
    for (final building in _buildings) {
      if (building.name.contains(text) || text.contains(building.name)) {
        return building;
      }
    }
    return null;
  }

  Building? _firstWhereId(String id) {
    for (final building in _buildings) {
      if (building.id == id) return building;
    }
    return null;
  }

  /// 动作参数里可能是建筑 id，展示时统一换回用户看得懂的名字。
  String _displayText(_AgentItem item, String text) {
    final ref = (item.action.args['building'] ?? '').toString();
    if (ref.isEmpty) return text;
    final building = _findBuilding(ref);
    if (building == null || building.name == ref) return text;
    return text.replaceAll(ref, building.name);
  }

  Future<void> _submit() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    if (_listening) {
      await VoiceService.stopListening();
      _listening = false;
    }
    setState(() {
      _busy = true;
      _error = null;
      _reply = null;
      _items = [];
    });
    try {
      final plan = await ApiService.planAgentCommand(
        text: text,
        page: widget.page,
        buildingId: _buildingId,
        offline: _offline,
      );
      if (!mounted) return;
      setState(() {
        _reply = plan.reply;
        _items = plan.actions.map((action) => _AgentItem(action: action)).toList();
        // 用户没选建筑时用后端实际使用的建筑回填，让顶部「当前建筑」不再空白
        if (_buildingId == null && plan.buildingId != null) {
          _buildingId = plan.buildingId;
          for (final building in _buildings) {
            if (building.id == plan.buildingId) {
              _selected = building;
              break;
            }
          }
        }
      });
      _input.clear();
      // 读动作直接执行，写动作留在卡片上等用户确认
      for (final item in _items.where((item) => !item.action.isWrite).toList()) {
        if (_closed || !mounted) break;
        await _run(item);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(_AgentItem item) async {
    if (!mounted) return;
    setState(() {
      item.status = _ItemStatus.running;
      item.error = null;
    });
    try {
      final result = await _execute(item.action);
      if (!mounted) return;
      setState(() {
        item.result = result;
        item.status = result.ok ? _ItemStatus.done : _ItemStatus.failed;
        item.error = result.ok ? null : (result.error ?? '执行失败');
      });
      if (result.ok && item.action.type == 'open_page') {
        final page = (result.data['page'] ?? '').toString();
        _closed = true;
        Navigator.of(context).pop();
        widget.onOpenPage(page);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        item.status = _ItemStatus.failed;
        item.error = e.toString();
      });
    }
  }

  /// 白名单分发：跳页与分享在本地完成，其余查询/诊断/新建走后端统一入口。
  Future<AgentExecutionResult> _execute(AgentAction action) async {
    switch (action.type) {
      case 'open_page':
        return AgentExecutionResult(
          ok: true,
          type: action.type,
          data: {'page': (action.args['page'] ?? '').toString()},
        );
      case 'share_map':
        final building =
            _findBuilding((action.args['building'] ?? '').toString());
        if (building == null) {
          return AgentExecutionResult.failure(
            action.type,
            '没有找到这栋建筑，请先在首页完成云端同步',
          );
        }
        final share = await ApiService.createBuildingShare(building.id);
        final code = (share['code'] ?? '').toString();
        return AgentExecutionResult(
          ok: true,
          type: action.type,
          message: code.isEmpty ? '分享码生成失败' : '分享码已生成，发给同事即可导入这份地图',
          data: share,
        );
      default:
        return ApiService.executeAgentAction(
          type: action.type,
          args: action.args,
          page: widget.page,
          buildingId: _buildingId,
          offline: _offline,
        );
    }
  }

  /// 用候选地点名重试导航：相当于把准确名字重新说了一遍。
  void _retryNavigate(_AgentItem from, String name) {
    final building = (from.action.args['building'] ?? '').toString();
    final args = <String, dynamic>{'query': name};
    if (building.isNotEmpty) args['building'] = building;
    final next = _AgentItem(
      action: AgentAction(type: 'navigate', args: args),
    );
    setState(() => _items.add(next));
    _run(next);
  }

  Future<void> _toggleVoice() async {
    if (_listening) {
      await VoiceService.stopListening();
      if (mounted) setState(() => _listening = false);
      return;
    }
    VoiceService.onSpeechResult = (text, isFinal) {
      if (!mounted) return;
      setState(() => _input.text = text);
      if (isFinal) {
        setState(() => _listening = false);
        _submit();
      }
    };
    VoiceService.onSpeechError = (message) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _error = message;
      });
    };
    final started = await VoiceService.startListening();
    if (!mounted) return;
    setState(() {
      _listening = started;
      if (!started) _error = '当前设备不支持语音输入，请直接打字';
    });
  }

  void _useSuggestion(String text) {
    _input.text = text;
    _submit();
  }

  /// 切换建筑：面板里的导航、诊断、建层都以当前建筑为准，选择按账号记住。
  Future<void> _pickBuilding() async {
    if (_buildings.isEmpty) {
      await _loadBuildings();
      if (!mounted) return;
      if (_buildings.isEmpty) {
        setState(() => _error = '还没有可选的建筑，请先在首页完成云端同步');
        return;
      }
    }
    final pickedId = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '选择建筑',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: MijiColors.text,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: _buildings
                    .map(
                      (building) => ListTile(
                        title: Text(
                          building.name,
                          style: const TextStyle(
                              fontSize: 14, color: MijiColors.text),
                        ),
                        subtitle: Text(
                          building.floorCount > 0
                              ? '${building.floorCount} 层'
                              : '还没有楼层',
                          style: const TextStyle(
                              fontSize: 12, color: MijiColors.subText),
                        ),
                        trailing: building.id == _buildingId
                            ? const Icon(Icons.check_rounded,
                                color: MijiColors.blue)
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(building.id),
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (pickedId == null || !mounted) return;

    Building? chosen;
    for (final building in _buildings) {
      if (building.id == pickedId) {
        chosen = building;
        break;
      }
    }
    setState(() {
      _selected = chosen;
      _buildingId = pickedId;
      _error = null;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        '${await cacheNamespace()}_$_buildingKey', pickedId);
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.78;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFD7E3F5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              _header(),
              _buildingBar(),
              Flexible(child: _body()),
              _inputBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [MijiColors.blue, MijiColors.purple],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.auto_awesome, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'AI 助手',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: MijiColors.text,
                  ),
                ),
                Text(
                  '一句话办事：查询、导航、诊断、建层',
                  style: TextStyle(fontSize: 12, color: MijiColors.subText),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, color: MijiColors.subText),
          ),
        ],
      ),
    );
  }

  /// 当前建筑条：一句话办事默认作用在这栋楼上，点这里随时换楼。
  Widget _buildingBar() {
    final name = _selected?.name ?? '按账号自动选择';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: _pickBuilding,
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  const Icon(Icons.apartment_rounded,
                      size: 16, color: MijiColors.subText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '当前建筑：$name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: MijiColors.subText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(Icons.expand_more_rounded,
                      size: 16, color: MijiColors.subText),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: _pickBuilding,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('切换建筑', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final children = <Widget>[];

    if (_error != null) {
      children.add(_bubble(
        icon: Icons.error_outline,
        color: const Color(0xFFFF6B6B),
        text: _error!,
      ));
    }
    if (_reply != null && _reply!.trim().isNotEmpty) {
      children.add(_bubble(
        icon: Icons.auto_awesome,
        color: MijiColors.blue,
        text: _reply!,
      ));
    }
    for (final item in _items) {
      children.add(_actionCard(item));
    }
    if (_busy) {
      children.add(const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      ));
    }
    if (children.isEmpty) {
      children.add(_suggestions());
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      shrinkWrap: true,
      children: children,
    );
  }

  Widget _suggestions() {
    const items = [
      '带我去 3 楼的洗手间',
      '图书馆建好没有',
      '3 层建得怎么样',
      '新建建筑 实验楼',
      '把图书馆分享给别人',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 8, 4, 10),
          child: Text(
            '试试这样说',
            style: TextStyle(fontSize: 13, color: MijiColors.subText),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: items
              .map((text) => GestureDetector(
                    onTap: () => _useSuggestion(text),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F6FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFDCE8FA)),
                      ),
                      child: Text(
                        text,
                        style: const TextStyle(
                          fontSize: 13,
                          color: MijiColors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ))
              .toList(),
        ),
      ],
    );
  }

  Widget _bubble({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 14,
                height: 1.45,
                color: MijiColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionCard(_AgentItem item) {
    final action = item.action;
    final result = item.result;
    final pendingWrite =
        action.isWrite && item.status == _ItemStatus.pending;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE4EDFA)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF739FD2).withOpacity(.08),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _displayText(item, action.title),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: MijiColors.text,
                  ),
                ),
              ),
              _statusIcon(item),
            ],
          ),
          if (pendingWrite) ...[
            const SizedBox(height: 8),
            Text(
              _displayText(item, action.confirmNote),
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                color: MijiColors.subText,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => setState(() => _items.remove(item)),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: () => _run(item),
                  child: const Text('确认执行'),
                ),
              ],
            ),
          ],
          if (item.status == _ItemStatus.running)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '正在执行…',
                style: TextStyle(fontSize: 13, color: MijiColors.subText),
              ),
            ),
          if (item.status == _ItemStatus.failed && item.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                item.error!,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: Color(0xFFFF6B6B),
                ),
              ),
            ),
          if (item.status == _ItemStatus.done && result != null) ...[
            if (result.message.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  result.message,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: MijiColors.text,
                  ),
                ),
              ),
            if (result.steps.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: result.steps
                      .map((step) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '· $step',
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: MijiColors.subText,
                              ),
                            ),
                          ))
                      .toList(),
                ),
              ),
            if (result.shareCode.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '分享码 ${result.shareCode}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.6,
                          color: MijiColors.blue,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _copy(result.shareCode),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('复制'),
                    ),
                  ],
                ),
              ),
            // 没命中的导航：把楼里已命名的地点做成候选，点一下直接导航
            if (action.type == 'navigate' &&
                !result.matched &&
                result.candidateNames.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text(
                '点一下直接导航：',
                style: TextStyle(fontSize: 12, color: MijiColors.subText),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: result.candidateNames
                    .map(
                      (name) => GestureDetector(
                        onTap: () => _retryNavigate(item, name),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F6FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: MijiColors.blue.withOpacity(.35)),
                          ),
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: MijiColors.blue,
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
            if (action.type == 'navigate' && result.message.trim().isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => VoiceService.speak(result.message),
                  icon: const Icon(Icons.volume_up_rounded, size: 16),
                  label: const Text('播报'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _statusIcon(_AgentItem item) {
    switch (item.status) {
      case _ItemStatus.running:
        return const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      case _ItemStatus.done:
        return const Icon(Icons.check_circle_rounded,
            size: 18, color: MijiColors.mint);
      case _ItemStatus.failed:
        return const Icon(Icons.error_rounded,
            size: 18, color: Color(0xFFFF6B6B));
      case _ItemStatus.pending:
        return Icon(
          item.action.isWrite ? Icons.warning_amber_rounded : Icons.schedule,
          size: 18,
          color: item.action.isWrite
              ? const Color(0xFFFFA726)
              : MijiColors.subText,
        );
    }
  }

  Widget _inputBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFEDF3FB))),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              enabled: !_busy,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _submit(),
              style: const TextStyle(fontSize: 14, color: MijiColors.text),
              decoration: InputDecoration(
                hintText: _listening ? '正在听…请说出你要做的事' : '想做什么？比如：带我去 3 楼的洗手间',
                hintStyle: const TextStyle(
                    fontSize: 13, color: Color(0xFF9DB2CE)),
                filled: true,
                fillColor: const Color(0xFFF4F8FF),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _roundButton(
            icon: _listening ? Icons.stop_rounded : Icons.mic_none_rounded,
            onTap: _busy ? null : _toggleVoice,
            background: _listening
                ? const Color(0xFFFF8F7A)
                : const Color(0xFFEAF2FF),
            foreground:
                _listening ? Colors.white : MijiColors.blue,
          ),
          const SizedBox(width: 8),
          _roundButton(
            icon: Icons.arrow_upward_rounded,
            onTap: _busy ? null : _submit,
            background: MijiColors.blue,
            foreground: Colors.white,
          ),
        ],
      ),
    );
  }

  Widget _roundButton({
    required IconData icon,
    required VoidCallback? onTap,
    required Color background,
    required Color foreground,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, size: 20, color: foreground),
      ),
    );
  }
}
