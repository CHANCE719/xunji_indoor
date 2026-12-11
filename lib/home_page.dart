import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/api_config.dart';
import 'models/building.dart';
import 'services/api_service.dart';
import 'services/local_store.dart';
import 'user_manager.dart';
import 'xunji_visual_system.dart';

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

class _HomePageState extends State<HomePage> {
  bool _healthLoading = true;
  String? _healthError;
  Map<String, dynamic>? _health;

  bool _buildingsLoading = true;
  String? _buildingsError;
  List<Building> _buildings = [];
  bool _offline = false;
  bool _syncing = false;

  String? _lastUserId;

  @override
  void initState() {
    super.initState();
    _loadHealth();
    _loadBuildings();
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
      if (!mounted) return;
      setState(() {
        _buildings = buildings;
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
                          colors: [XunJiColors.cyan, XunJiColors.blue]),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: XunJiColors.blue.withOpacity(.25),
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
                    child: Text('寻迹',
                        style: TextStyle(
                            color: XunJiColors.ink,
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1)),
                  ),
                  XunJiCircleIconButton(
                    icon: Icons.smart_toy_rounded,
                    onTap: () =>
                        Navigator.pushNamed(context, '/assistant'),
                  ),
                  const SizedBox(width: 10),
                  XunJiAvatar(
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
                      color: XunJiColors.subText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 22),
              _buildServerCard(),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: XunJiFeatureCard(
                      title: '室内导航',
                      subtitle: '选择楼层\n计算路线',
                      icon: Icons.near_me_rounded,
                      color: XunJiColors.blue,
                      secondColor: XunJiColors.cyan,
                      onTap: widget.onOpenNavigation,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: XunJiFeatureCard(
                      title: '采集建图',
                      subtitle: '录制视频\n重建路网',
                      icon: Icons.videocam_rounded,
                      color: XunJiColors.purple,
                      secondColor: const Color(0xFFE9DEFF),
                      onTap: widget.onOpenCapture,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              XunJiSectionHeader(
                title: '地图库',
                trailing: '刷新',
                onTrailing: _loadBuildings,
              ),
              if (_offline) ...[
                const SizedBox(height: 8),
                const Text('离线模式：地图库来自本地缓存，新建内容待云端同步',
                    style: TextStyle(color: XunJiColors.coral, fontSize: 12)),
              ],
              const SizedBox(height: 14),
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
        ? XunJiColors.coral
        : connected
            ? XunJiColors.mint
            : XunJiColors.subText;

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
                          color: XunJiColors.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 2),
                    Text(ApiConfig.baseUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: XunJiColors.subText, fontSize: 12)),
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
                    const TextStyle(color: XunJiColors.coral, fontSize: 12)),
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
                      color: XunJiColors.subText, fontSize: 12)),
            ],
          ],
          const SizedBox(height: 6),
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
    final color = ok ? XunJiColors.mint : XunJiColors.coral;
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
                style: const TextStyle(color: XunJiColors.coral)),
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
                size: 56, color: XunJiColors.blue),
            const SizedBox(height: 10),
            const Text('暂无建筑地图',
                style: TextStyle(
                    color: XunJiColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Text('去“采集”页新建建筑并上传重建视频',
                style:
                    TextStyle(color: XunJiColors.subText, fontSize: 13)),
            const SizedBox(height: 12),
            XunJiPrimaryButton(
              text: '去采集建图',
              icon: Icons.videocam_rounded,
              onPressed: widget.onOpenCapture,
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
                    color: XunJiColors.blue.withOpacity(.10),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.apartment_rounded,
                      color: XunJiColors.blue),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(building.name,
                          style: const TextStyle(
                              color: XunJiColors.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text('${building.floorCount} 个楼层',
                          style: const TextStyle(
                              color: XunJiColors.subText, fontSize: 13)),
                      if (building.pending)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: XunJiColors.coral.withOpacity(.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text('待同步',
                              style: TextStyle(
                                  color: XunJiColors.coral, fontSize: 10)),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: XunJiColors.subText),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
