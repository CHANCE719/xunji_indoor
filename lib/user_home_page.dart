import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'user_manager.dart';
import 'xunji_visual_system.dart';

class UserHomePage extends StatefulWidget {
  const UserHomePage({super.key});
  @override
  State<UserHomePage> createState() => _UserHomePageState();
}

class _UserHomePageState extends State<UserHomePage> {
  Future<void> _login() async => Navigator.pushNamed(context, '/login');
  void _logout() { showDialog(context: context, builder: (_) => AlertDialog(title: const Text('退出登录'), content: const Text('确定要退出登录吗？'), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')), TextButton(onPressed: () { Provider.of<UserManager>(context, listen: false).logout(); Navigator.pop(context); }, child: const Text('确定'))])); }

  @override
  Widget build(BuildContext context) {
    final userManager = Provider.of<UserManager>(context, listen: true);
    return XunJiScaffold(
      title: '我的',
      subtitle: '个人中心与设置',
      showBack: false,
      child: ListView(children: [
        userManager.isLoggedIn && userManager.currentUser != null ? _loggedCard(userManager) : _guestCard(),
        const SizedBox(height: 20),
        _menuItem(Icons.person_rounded, '个人信息', '查看和编辑个人资料', () => Navigator.pushNamed(context, '/profile')),
        _menuItem(Icons.settings_rounded, '设置', '应用设置和偏好', () => Navigator.pushNamed(context, '/settings')),
        _menuItem(Icons.history_rounded, '历史记录', '查看使用历史', () => Navigator.pushNamed(context, '/history')),
        _menuItem(Icons.help_rounded, '帮助', '查看使用指南', () => Navigator.pushNamed(context, '/help')),
        const SizedBox(height: 90),
      ]),
    );
  }

  Widget _loggedCard(UserManager manager) => FrostCard(child: Row(children: [
    XunJiAvatar(url: manager.currentUser?.avatarUrl),
    const SizedBox(width: 16),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(manager.currentUser!.username, style: const TextStyle(color: XunJiColors.ink, fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text(manager.currentUser!.email, style: const TextStyle(color: XunJiColors.subText)),
      const SizedBox(height: 8),
      Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: XunJiColors.mint.withOpacity(.16), borderRadius: BorderRadius.circular(20)), child: const Text('已认证', style: TextStyle(color: XunJiColors.mint, fontWeight: FontWeight.w800, fontSize: 12))),
    ])),
    IconButton(onPressed: _logout, icon: const Icon(Icons.logout_rounded, color: XunJiColors.subText)),
  ]));

  Widget _guestCard() => FrostCard(child: Column(children: [
    const Icon(Icons.person_outline_rounded, size: 70, color: XunJiColors.blue),
    const SizedBox(height: 12),
    const Text('未登录', style: TextStyle(color: XunJiColors.ink, fontSize: 23, fontWeight: FontWeight.w900)),
    const SizedBox(height: 16),
    XunJiPrimaryButton(text: '立即登录', icon: Icons.login_rounded, onPressed: _login),
  ]));

  Widget _menuItem(IconData icon, String title, String subtitle, VoidCallback onTap) => Padding(padding: const EdgeInsets.only(bottom: 12), child: FrostCard(onTap: onTap, child: Row(children: [Container(width: 46, height: 46, decoration: BoxDecoration(color: XunJiColors.blue.withOpacity(.10), borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: XunJiColors.blue)), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(color: XunJiColors.ink, fontWeight: FontWeight.w900, fontSize: 16)), const SizedBox(height: 4), Text(subtitle, style: const TextStyle(color: XunJiColors.subText))])), const Icon(Icons.chevron_right_rounded, color: XunJiColors.subText)])));
}
