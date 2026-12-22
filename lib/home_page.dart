import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'models/building.dart';
import 'services/api_service.dart';
import 'services/local_store.dart';
import 'user_manager.dart';
import 'miji_visual_system.dart';

class HomePage extends StatefulWidget {
  final VoidCallback onOpenNavigation;
  final VoidCallback onOpenCapture;
  final VoidCallback onOpenProfile;
  final ValueChanged<String>? onOpenBuilding;

  const HomePage({
    super.key,
    required this.onOpenNavigation,
    required this.onOpenCapture,
    required this.onOpenProfile,
    this.onOpenBuilding,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  bool _healthLoading = true;
  String? _healthError;
  Map<String, dynamic>? _health;

  bool _buildingsLoading = true;
  String? _buildingsError;
  List<Building> _buildings = [];
  bool _offline = false;
  bool _syncing = false;

  /// 本地待同步条目数与已缓存整栋路网的建筑，用于首页状态提示。
  int _pendingCount = 0;
  final Set<String> _cachedBuildingIds = {};

  /// 自动重试同步的定时器（前台每 30 秒尝试一次，失败按退避等待）。
  Timer? _autoSyncTimer;

  String? _lastUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadHealth();
    _loadBuildings();
    _autoSyncTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _autoSync());
    _autoSync();
  }

  @override
  void dispose() {
    _autoSyncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从后台回到前台时补一次自动重试同步。
    if (state == AppLifecycleState.resumed) _autoSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.watch<UserManager>().currentUser?.id;
    if (userId != _lastUserId) {
      _lastUserId = userId;
      _loadBuildings();
    }
  }

  Future<void> _loadHealth() async {
    setState(() {
      _healthLoading = true;
      _healthError = null;
    });
    try {
      final health = await ApiService.health();
      if (!mounted) return;
      setState(() {
        _health = health;
        _healthLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _healthError = e.toString();
        _health = null;
        _healthLoading = false;
      });
    }
  }

  Future<void> _loadBuildings({bool force = false}) async {
    setState(() {
      _buildingsLoading = true;
      _buildingsError = null;
    });
    try {
      final userId =
          Provider.of<UserManager>(context, listen: false).currentUser?.id;
      final buildings =
          await LocalStore().loadBuildings(userId: userId, force: force);
      final pending = await LocalStore().pendingCount();
      final cached = <String>{};
      for (final building in buildings) {
        if (building.pending) continue;
        if (await LocalStore().buildingGraphJson(building.id) != null) {
          cached.add(building.id);
        }
      }
      if (!mounted) return;
      setState(() {
        _buildings = buildings;
        _pendingCount = pending;
        _cachedBuildingIds
          ..clear()
          ..addAll(cached);
        _buildingsLoading = false;
        _offline = LocalStore().isOffline;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _buildingsError = e.toString();
        _buildingsLoading = false;
      });
    }
  }

  /// 自动重试同步：只在成功上传时给提示，避免离线时反复打扰。
  Future<void> _autoSync() async {
    if (!mounted || _syncing) return;
    final result = await LocalStore().autoSyncIfNeeded();
    if (!mounted) return;
    if (result == null) {
      // 无待同步数据，或在退避等待中：只顺手刷新待同步数量。
      final pending = await LocalStore().pendingCount();
      if (mounted && pending != _pendingCount) {
        setState(() => _pendingCount = pending);
      }
      return;
    }
    if (result.synced == 0) {
      setState(() => _pendingCount = result.remaining);
      return;
    }
    await _refreshAll();
    _showSnack('已自动同步 ${result.synced} 项本地数据');
  }

  /// 云端同步：把离线新建的建筑/楼层推送到服务器，再刷新本地缓存。
  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    if (!await LocalStore().ensureConnectivity(force: true)) {
      await _refreshAll();
      if (!mounted) return;
      setState(() => _syncing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('仍无法连接服务器，请联网后重试')),
      );
      return;
    }
    final result = await LocalStore().syncPending();
    await _refreshAll();
    if (!mounted) return;
    setState(() => _syncing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.error == null
            ? '云端同步完成：上传 ${result.synced} 项本地数据'
            : '同步中断（已上传 ${result.synced} 项，剩 ${result.remaining} 项待同步）：${result.error}'),
      ),
    );
  }

  Future<void> _refreshAll() async {
    await Future.wait([_loadHealth(), _loadBuildings(force: true)]);
  }

  /// 一键缓存整栋楼：各层路网 + 整栋路网写本地，之后离线也能看地图与 3D 总览。
  Future<void> _cacheBuildingOffline(Building building) async {
    if (building.pending) {
      _showSnack('该建筑还未同步到服务器，请先点「云端同步」再缓存');
      return;
    }
    if (!await LocalStore().ensureConnectivity(force: true)) {
      _showSnack('离线状态无法缓存，请连接服务器后重试');
      return;
    }
    _showSnack('正在缓存「${building.name}」的楼层与路网…');
    try {
      final floors = await LocalStore().cacheBuilding(building.id);
      await _loadBuildings();
      if (!mounted) return;
      _showSnack('已缓存「${building.name}」$floors 层路网，离线可看地图与 3D 总览');
    } catch (e) {
      _showSnack('缓存失败：$e');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 分享地图：展示/生成分享码，可复制或撤销。
  Future<void> _openShareDialog(Building building) async {
    if (building.pending) {
      _showSnack('该建筑还未同步到服务器，请先在首页点「云端同步」');
      return;
    }
    if (!await LocalStore().ensureConnectivity()) {
      _showSnack('离线状态无法分享，请连接服务器后重试');
      return;
    }
    Map<String, dynamic>? share;
    String? error;
    try {
      share = await ApiService.getBuildingShare(building.id);
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final code = (share?['code'] ?? '').toString();
          final hasCode = code.isNotEmpty;
          return AlertDialog(
            title: Text('分享「${building.name}」'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '把分享码发给其他人，对方在首页「导入分享地图」输入后，'
                    '就会复制一份到他的地图库：含楼层、路网、区域与 3D 总览'
                    '（扫描范围/通道/区域），不含点云文件，导入后可以直接导航。',
                    style: TextStyle(
                        color: MijiColors.subText, fontSize: 13, height: 1.5),
                  ),
                  const SizedBox(height: 16),
                  if (hasCode)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 18),
                      decoration: BoxDecoration(
                        color: MijiColors.blue.withOpacity(.08),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          SelectableText(
                            code,
                            style: const TextStyle(
                              color: MijiColors.blue,
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 6,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text('已被导入 ${share?['importCount'] ?? 0} 次',
                              style: const TextStyle(
                                  color: MijiColors.subText, fontSize: 12)),
                        ],
                      ),
                    )
                  else if (error == null)
                    const Text('还没有分享码，点击下方「生成分享码」创建。',
                        style: TextStyle(color: MijiColors.subText)),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!,
                        style: const TextStyle(
                            color: MijiColors.coral, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              if (hasCode)
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    _showSnack('分享码已复制');
                  },
                  child: const Text('复制'),
                ),
              if (hasCode)
                TextButton(
                  onPressed: () async {
                    try {
                      await ApiService.revokeBuildingShare(building.id);
                      setDialogState(() {
                        share = {'code': null, 'importCount': 0};
                        error = null;
                      });
                    } catch (e) {
                      setDialogState(() => error = e.toString());
                    }
                  },
                  child: const Text('撤销分享',
                      style: TextStyle(color: MijiColors.coral)),
                ),
              if (!hasCode)
                TextButton(
                  onPressed: () async {
                    try {
                      final created =
                          await ApiService.createBuildingShare(building.id);
                      setDialogState(() {
                        share = created;
                        error = null;
                      });
                    } catch (e) {
                      setDialogState(() => error = e.toString());
                    }
                  },
                  child: const Text('生成分享码'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 导入分享地图：输入分享码 → 预览 → 导入。
  Future<void> _openImportDialog() async {
    if (!await LocalStore().ensureConnectivity()) {
      _showSnack('离线状态无法导入，请连接服务器后重试');
      return;
    }
    final controller = TextEditingController();
    Map<String, dynamic>? preview;
    String? error;
    bool busy = false;
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> lookup() async {
            final code = controller.text.trim().toUpperCase();
            if (code.isEmpty) {
              setDialogState(() => error = '请输入分享码');
              return;
            }
            setDialogState(() {
              busy = true;
              error = null;
              preview = null;
            });
            try {
              final data = await ApiService.previewShare(code);
              setDialogState(() => preview = data);
            } catch (e) {
              setDialogState(() => error = e.toString());
            } finally {
              setDialogState(() => busy = false);
            }
          }

          Future<void> doImport() async {
            final code = controller.text.trim().toUpperCase();
            setDialogState(() {
              busy = true;
              error = null;
            });
            try {
              final data = await ApiService.importShare(code);
              final name = (data['building'] as Map?)?['name']?.toString() ??
                  '地图';
              Navigator.pop(dialogContext);
              _showSnack('已导入「$name」，可直接导航');
              await _loadBuildings(force: true);
            } catch (e) {
              setDialogState(() {
                error = e.toString();
                busy = false;
              });
            }
          }

          return AlertDialog(
            title: const Text('导入分享地图'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '输入对方提供的 8 位分享码，导入后会复制一份到你的地图库。',
                    style: TextStyle(
                        color: MijiColors.subText, fontSize: 13, height: 1.5),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      hintText: '例如 AB3K7M9Q',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) {
                      if (preview != null || error != null) {
                        setDialogState(() {
                          preview = null;
                          error = null;
                        });
                      }
                    },
                  ),
                  if (busy) ...[
                    const SizedBox(height: 14),
                    const LinearProgressIndicator(minHeight: 3),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!,
                        style: const TextStyle(
                            color: MijiColors.coral, fontSize: 12)),
                  ],
                  if (preview != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: MijiColors.mint.withOpacity(.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preview!['name']?.toString() ?? '未命名建筑',
                            style: const TextStyle(
                                color: MijiColors.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${preview!['floorCount'] ?? 0} 个楼层 · '
                            '${preview!['nodeCount'] ?? 0} 个标记点 · '
                            '${preview!['edgeCount'] ?? 0} 条通道',
                            style: const TextStyle(
                                color: MijiColors.subText, fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Text('分享者：${preview!['ownerName'] ?? '未知'}',
                              style: const TextStyle(
                                  color: MijiColors.subText, fontSize: 12)),
                          if (preview!['isSelf'] == true) ...[
                            const SizedBox(height: 6),
                            const Text('这是你自己分享的建筑，导入会生成一份副本',
                                style: TextStyle(
                                    color: MijiColors.coral, fontSize: 12)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              if (preview == null)
                TextButton(
                  onPressed: busy ? null : lookup,
                  child: const Text('查询'),
                )
              else
                TextButton(
                  onPressed: busy ? null : doImport,
                  child: const Text('导入到我的地图库'),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 重命名建筑。
  Future<void> _renameBuilding(Building building) async {
    final controller = TextEditingController(text: building.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重命名建筑'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: '建筑名称'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('保存')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || name == building.name) return;
    if (building.pending) {
      await LocalStore().renameBuilding(building.id, name);
      await _loadBuildings();
      _showSnack('已重命名（本地待同步）');
      return;
    }
    if (!await LocalStore().ensureConnectivity()) {
      _showSnack('离线状态无法修改云端建筑，请联网后重试');
      return;
    }
    try {
      await ApiService.updateBuilding(building.id, name);
      await LocalStore().renameBuilding(building.id, name);
      await _loadBuildings(force: true);
      _showSnack('已重命名为「$name」');
    } catch (e) {
      _showSnack('重命名失败：$e');
    }
  }

  /// 删除建筑（连带楼层、路网、区域与分享码）。
  Future<void> _deleteBuilding(Building building) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('删除「${building.name}」？'),
        content: const Text('该建筑的楼层、路网、区域与分享码会一并删除，无法恢复。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: MijiColors.coral),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (building.pending) {
      await LocalStore().removeBuilding(building.id);
      await _loadBuildings();
      _showSnack('已删除本地待同步建筑');
      return;
    }
    if (!await LocalStore().ensureConnectivity()) {
      _showSnack('离线状态无法删除云端建筑，请联网后重试');
      return;
    }
    try {
      await ApiService.deleteBuilding(building.id);
      await LocalStore().removeBuilding(building.id);
      await _loadBuildings(force: true);
      _showSnack('已删除「${building.name}」');
    } catch (e) {
      _showSnack('删除失败：$e');
    }
  }

  static String _floorStatusLabel(String status) {
    switch (status) {
      case 'ready':
        return '可用';
      case 'processing':
        return '重建中';
      case 'failed':
        return '重建失败';
      default:
        return '空楼层';
    }
  }

  /// 楼层管理：重命名 / 调整楼层号 / 删除楼层。
  Future<void> _openFloorManager(Building building) async {
    // 待同步建筑在服务器上还不存在，只能读本地缓存。
    Future<List<FloorInfo>> fetchFloors() => building.pending
        ? LocalStore().cachedFloors(building.id)
        : LocalStore().loadFloors(building.id, force: true);

    List<FloorInfo> floors;
    try {
      floors = await fetchFloors();
    } catch (e) {
      _showSnack('读取楼层失败：$e');
      return;
    }
    if (!mounted) return;
    var busy = false;
    var changed = false;

    Future<Map<String, Object>?> renameDialog(FloorInfo floor) async {
      final nameController = TextEditingController(text: floor.name);
      final levelController = TextEditingController(text: '${floor.level}');
      String? error;
      final result = await showDialog<Map<String, Object>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('重命名楼层'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: levelController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '楼层号（如 1、-1）',
                    helperText: '楼层号参与跨层距离计算',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: '楼层名称'),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(error!,
                        style: const TextStyle(
                            color: MijiColors.coral, fontSize: 12)),
                  ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消')),
              FilledButton(
                onPressed: () {
                  final level = int.tryParse(levelController.text.trim());
                  final name = nameController.text.trim();
                  if (level == null) {
                    setDialogState(() => error = '楼层号必须是整数');
                    return;
                  }
                  if (name.isEmpty) {
                    setDialogState(() => error = '楼层名称不能为空');
                    return;
                  }
                  Navigator.pop(dialogContext, {'level': level, 'name': name});
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
      nameController.dispose();
      levelController.dispose();
      return result;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> refresh() async {
            setDialogState(() => busy = true);
            try {
              floors = await fetchFloors();
            } catch (_) {
              // 刷新失败时保留当前列表，避免弹窗内容闪空。
            }
            setDialogState(() => busy = false);
          }

          Future<void> renameFloor(FloorInfo floor) async {
            if (busy) return;
            final result = await renameDialog(floor);
            if (result == null) return;
            final level = result['level'] as int;
            final name = result['name'] as String;
            if (level == floor.level && name == floor.name) return;
            final local = floor.pending || building.pending;
            if (!local && !await LocalStore().ensureConnectivity()) {
              _showSnack('离线状态无法修改云端楼层，请联网后重试');
              return;
            }
            setDialogState(() => busy = true);
            try {
              if (local) {
                await LocalStore()
                    .renameFloor(floor.id, name: name, level: level);
              } else {
                await ApiService.updateFloor(building.id, floor.id,
                    name: name, level: level);
                await LocalStore()
                    .renameFloor(floor.id, name: name, level: level);
              }
              changed = true;
              await refresh();
              _showSnack('楼层已更新');
            } catch (e) {
              setDialogState(() => busy = false);
              _showSnack('修改楼层失败：$e');
            }
          }

          Future<void> deleteFloor(FloorInfo floor) async {
            if (busy) return;
            final ok = await showDialog<bool>(
              context: context,
              builder: (confirmContext) => AlertDialog(
                title: Text('删除「${floor.level} 层 · ${floor.name}」？'),
                content: const Text('该楼层的标记点、通道、区域会一并删除，无法恢复。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(confirmContext, false),
                      child: const Text('取消')),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: MijiColors.coral),
                    onPressed: () => Navigator.pop(confirmContext, true),
                    child: const Text('删除'),
                  ),
                ],
              ),
            );
            if (ok != true) return;
            final local = floor.pending || building.pending;
            if (!local && !await LocalStore().ensureConnectivity()) {
              _showSnack('离线状态无法删除云端楼层，请联网后重试');
              return;
            }
            setDialogState(() => busy = true);
            try {
              if (!local) {
                await ApiService.deleteFloor(building.id, floor.id);
              }
              await LocalStore().removeFloor(floor.id);
              changed = true;
              await refresh();
              _showSnack('已删除该楼层');
            } catch (e) {
              setDialogState(() => busy = false);
              _showSnack('删除楼层失败：$e');
            }
          }

          return AlertDialog(
            title: Text('楼层管理 · ${building.name}'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('可重命名楼层、修正楼层号，或删除整层路网。',
                      style: TextStyle(
                          color: MijiColors.subText,
                          fontSize: 12,
                          height: 1.4)),
                  if (LocalStore().isOffline)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('当前离线：仅能修改本地待同步的楼层',
                          style: TextStyle(
                              color: MijiColors.coral, fontSize: 12)),
                    ),
                  const SizedBox(height: 8),
                  if (busy) const LinearProgressIndicator(minHeight: 2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: SingleChildScrollView(
                        child: floors.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.symmetric(vertical: 18),
                                child: Text('该建筑还没有楼层',
                                    style:
                                        TextStyle(color: MijiColors.subText)),
                              )
                            : Column(
                                children: [
                                  for (final floor in floors)
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      title: Text(
                                          '${floor.level} 层 · ${floor.name}',
                                          style: const TextStyle(
                                              color: MijiColors.ink,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700)),
                                      subtitle: Text(
                                        '${floor.nodeCount} 个标记点 · '
                                        '${floor.pending ? '待同步' : _floorStatusLabel(floor.status)}',
                                        style: const TextStyle(
                                            color: MijiColors.subText,
                                            fontSize: 12),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: '重命名',
                                            icon: const Icon(
                                                Icons.edit_rounded,
                                                size: 20,
                                                color: MijiColors.blue),
                                            onPressed: busy
                                                ? null
                                                : () => renameFloor(floor),
                                          ),
                                          IconButton(
                                            tooltip: '删除楼层',
                                            icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 20,
                                                color: MijiColors.coral),
                                            onPressed: busy
                                                ? null
                                                : () => deleteFloor(floor),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('完成')),
            ],
          );
        },
      ),
    );
    if (changed) await _loadBuildings(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final userManager = context.watch<UserManager>();
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [MijiColors.cyan, MijiColors.blue]),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: MijiColors.blue.withOpacity(.25),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.near_me_rounded,
                        color: Colors.white, size: 26),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('觅迹',
                        style: TextStyle(
                            color: MijiColors.ink,
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1)),
                  ),
                  MijiCircleIconButton(
                    icon: Icons.smart_toy_rounded,
                    onTap: () =>
                        Navigator.pushNamed(context, '/assistant'),
                  ),
                  const SizedBox(width: 10),
                  MijiAvatar(
                    url: userManager.isLoggedIn
                        ? userManager.currentUser?.avatarUrl
                        : null,
                    onTap: widget.onOpenProfile,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('室内导航与空间重建',
                  style: TextStyle(
                      color: MijiColors.subText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 22),
              _buildServerCard(),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: MijiFeatureCard(
                      title: '室内导航',
                      subtitle: '选择楼层\n计算路线',
                      icon: Icons.near_me_rounded,
                      color: MijiColors.blue,
                      secondColor: MijiColors.cyan,
                      onTap: widget.onOpenNavigation,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: MijiFeatureCard(
                      title: '采集建图',
                      subtitle: '录制视频\n重建路网',
                      icon: Icons.videocam_rounded,
                      color: MijiColors.purple,
                      secondColor: const Color(0xFFE9DEFF),
                      onTap: widget.onOpenCapture,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              MijiSectionHeader(
                title: '地图库',
                trailing: '刷新',
                onTrailing: _loadBuildings,
              ),
              if (_offline) ...[
                const SizedBox(height: 8),
                const Text('离线模式：地图库来自本地缓存，新建内容待云端同步',
                    style: TextStyle(color: MijiColors.coral, fontSize: 12)),
              ],
              const SizedBox(height: 12),
              _buildImportTile(),
              const SizedBox(height: 12),
              _buildBuildings(),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServerCard() {
    final connected = _health?['status'] == 'ok';
    final Color color = _healthError != null
        ? MijiColors.coral
        : connected
            ? MijiColors.mint
            : MijiColors.subText;

    return FrostCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withOpacity(.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  _healthError != null
                      ? Icons.cloud_off_rounded
                      : Icons.dns_rounded,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _healthLoading
                          ? '正在检查服务器...'
                          : _healthError != null
                              ? '服务器未连接'
                              : '服务器已连接',
                      style: const TextStyle(
                          color: MijiColors.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _healthLoading
                          ? '正在连接云端服务…'
                          : _healthError != null
                              ? '请检查网络，或在「设置」中修改服务地址'
                              : '路网、账号与三维服务均可用',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: MijiColors.subText, fontSize: 12),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () async {
                  await Navigator.pushNamed(context, '/settings');
                  _loadHealth();
                  _loadBuildings();
                },
                child: const Text('设置'),
              ),
            ],
          ),
          if (_healthLoading) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 3),
          ] else if (_healthError != null) ...[
            const SizedBox(height: 10),
            Text(_healthError!,
                style:
                    const TextStyle(color: MijiColors.coral, fontSize: 12)),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _loadHealth,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statusChip('数据库', _health?['database'] == true),
                _statusChip('GPU', _health?['gpu'] == true),
                _statusChip('SLAM3R', _health?['slam3r'] == true),
              ],
            ),
            if ((_health?['message'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_health!['message'].toString(),
                  style: const TextStyle(
                      color: MijiColors.subText, fontSize: 12)),
            ],
          ],
          const SizedBox(height: 6),
          if (_pendingCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('$_pendingCount 项本地数据待同步，联网后会自动重试',
                  style:
                      const TextStyle(color: MijiColors.coral, fontSize: 12)),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _syncing ? null : _syncNow,
              icon: const Icon(Icons.cloud_sync_rounded, size: 18),
              label: Text(_syncing ? '同步中...' : '云端同步'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String label, bool ok) {
    final color = ok ? MijiColors.mint : MijiColors.coral;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text('$label ${ok ? '正常' : '不可用'}',
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }

  Widget _buildImportTile() {
    return FrostCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: _openImportDialog,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: MijiColors.mint.withOpacity(.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.qr_code_2_rounded,
                color: MijiColors.mint),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('导入分享地图',
                    style: TextStyle(
                        color: MijiColors.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w900)),
                SizedBox(height: 2),
                Text('输入他人的分享码，立即获得可用地图',
                    style:
                        TextStyle(color: MijiColors.subText, fontSize: 12)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: MijiColors.subText),
        ],
      ),
    );
  }

  Widget _buildBuildings() {
    if (_buildingsLoading) {
      return const FrostCard(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(8),
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }
    if (_buildingsError != null) {
      return FrostCard(
        child: Column(
          children: [
            Text(_buildingsError!,
                style: const TextStyle(color: MijiColors.coral)),
            const SizedBox(height: 8),
            TextButton(onPressed: _loadBuildings, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_buildings.isEmpty) {
      return FrostCard(
        child: Column(
          children: [
            const Icon(Icons.map_outlined,
                size: 56, color: MijiColors.blue),
            const SizedBox(height: 10),
            const Text('暂无建筑地图',
                style: TextStyle(
                    color: MijiColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Text('去“采集”页新建建筑并上传重建视频',
                style:
                    TextStyle(color: MijiColors.subText, fontSize: 13)),
            const SizedBox(height: 12),
            MijiPrimaryButton(
              text: '去采集建图',
              icon: Icons.videocam_rounded,
              onPressed: widget.onOpenCapture,
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: _openImportDialog,
              child: const Text('或导入他人分享的地图'),
            ),
          ],
        ),
      );
    }
    return Column(
      children: _buildings.map((building) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FrostCard(
            padding: const EdgeInsets.all(16),
            onTap: () {
              final onOpenBuilding = widget.onOpenBuilding;
              if (onOpenBuilding != null) {
                onOpenBuilding(building.id);
              } else {
                widget.onOpenNavigation();
              }
            },
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: MijiColors.blue.withOpacity(.10),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.apartment_rounded,
                      color: MijiColors.blue),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(building.name,
                          style: const TextStyle(
                              color: MijiColors.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text(
                          '${building.floorCount} 个楼层'
                          '${_cachedBuildingIds.contains(building.id) ? ' · 已缓存' : ''}',
                          style: const TextStyle(
                              color: MijiColors.subText, fontSize: 13)),
                      if (building.pending)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: MijiColors.coral.withOpacity(.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text('待同步',
                              style: TextStyle(
                                  color: MijiColors.coral, fontSize: 10)),
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '管理',
                  icon: const Icon(Icons.more_horiz_rounded,
                      color: MijiColors.subText),
                  onSelected: (value) {
                    if (value == 'share') {
                      _openShareDialog(building);
                    } else if (value == 'rename') {
                      _renameBuilding(building);
                    } else if (value == 'floors') {
                      _openFloorManager(building);
                    } else if (value == 'cache') {
                      _cacheBuildingOffline(building);
                    } else if (value == 'delete') {
                      _deleteBuilding(building);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'share', child: Text('分享地图')),
                    PopupMenuItem(value: 'rename', child: Text('重命名建筑')),
                    PopupMenuItem(value: 'floors', child: Text('楼层管理')),
                    PopupMenuItem(
                        value: 'cache', child: Text('缓存离线地图')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('删除建筑',
                          style: TextStyle(color: MijiColors.coral)),
                    ),
                  ],
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: MijiColors.subText),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
