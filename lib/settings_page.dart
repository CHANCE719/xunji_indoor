import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/api_config.dart';
import 'services/api_service.dart';
import 'services/history_manager.dart';
import 'theme_manager.dart';
import 'xunji_visual_system.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _testing = false;

  Future<void> _editServerUrl() async {
    final controller = TextEditingController(text: ApiConfig.baseUrl);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('服务器地址'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'http://主机:端口',
                hintText: '例如 http://192.168.31.30:8000',
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              '默认 http://192.168.31.30:8000；设备需与后端电脑在同一 Wi-Fi，模拟器也用这个局域网地址。',
              style: TextStyle(color: XunJiColors.subText, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: () =>
                  Navigator.pop(context, controller.text.trim()),
              child: const Text('保存')),
        ],
      ),
    );
    if (value == null || value.isEmpty) return;
    try {
      await ApiConfig.setBaseUrl(value);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('服务器地址已更新：${ApiConfig.baseUrl}')),
      );
      setState(() {});
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _testServer() async {
    setState(() => _testing = true);
    try {
      final health = await ApiService.health();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('服务器状态'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row('状态', (health['status'] ?? '').toString()),
              _row('数据库', health['database'] == true ? '正常' : '不可用'),
              _row('GPU', health['gpu'] == true ? '正常' : '不可用'),
              _row('SLAM3R', health['slam3r'] == true ? '正常' : '不可用'),
              if ((health['message'] ?? '').toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(health['message'].toString(),
                      style: const TextStyle(
                          color: XunJiColors.subText, fontSize: 12)),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭')),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
              width: 70,
              child: Text(label,
                  style: const TextStyle(color: XunJiColors.subText))),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    color: XunJiColors.ink, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeManager = context.watch<ThemeManager>();
    return XunJiScaffold(
      title: '设置',
      subtitle: '服务器与应用偏好',
      child: ListView(
        children: [
          _section('服务器', [
            _navTile(
              icon: Icons.dns_rounded,
              title: '服务器地址',
              subtitle: ApiConfig.baseUrl,
              onTap: _editServerUrl,
            ),
            _navTile(
              icon: Icons.network_check_rounded,
              title: '测试服务器连接',
              subtitle: _testing ? '检测中...' : '检查数据库、GPU 与 SLAM3R 状态',
              onTap: _testing ? null : _testServer,
            ),
          ]),
          const SizedBox(height: 16),
          _section('外观', [
            SwitchListTile(
              value: themeManager.isDarkMode,
              onChanged: themeManager.toggleDarkMode,
              activeColor: XunJiColors.blue,
              title: const Text('深色模式',
                  style: TextStyle(
                      color: XunJiColors.ink,
                      fontWeight: FontWeight.w800)),
              subtitle: const Text('切换深色主题',
                  style: TextStyle(color: XunJiColors.subText)),
            ),
          ]),
          const SizedBox(height: 16),
          _section('数据与隐私', [
            _navTile(
              icon: Icons.cleaning_services_rounded,
              title: '清除本地历史',
              subtitle: '只删除本机历史记录，不影响服务器数据',
              onTap: _clearHistory,
            ),
            _navTile(
              icon: Icons.privacy_tip_rounded,
              title: '隐私政策',
              subtitle: '查看隐私政策',
              onTap: () => Navigator.pushNamed(context, '/privacy'),
            ),
          ]),
          const SizedBox(height: 16),
          _section('关于', [
            _navTile(
              icon: Icons.info_rounded,
              title: '版本信息',
              subtitle: '寻迹·室内导航 v1.0.0',
              onTap: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('版本信息'),
                  content: const Text('寻迹·室内导航 v1.0.0\nFlutter + FastAPI + SLAM3R'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('确定')),
                  ],
                ),
              ),
            ),
          ]),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return FrostCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Text(title,
                style: const TextStyle(
                    color: XunJiColors.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w900)),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _navTile({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: XunJiColors.blue.withOpacity(.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, color: XunJiColors.blue),
      ),
      title: Text(title,
          style: const TextStyle(
              color: XunJiColors.ink, fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: XunJiColors.subText)),
      trailing: const Icon(Icons.chevron_right_rounded,
          color: XunJiColors.subText),
    );
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除本地历史'),
        content: const Text('确定要删除本机所有历史记录吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确定')),
        ],
      ),
    );
    if (confirmed != true) return;
    await HistoryManager().clearHistory();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('本地历史已清除')));
  }
}
