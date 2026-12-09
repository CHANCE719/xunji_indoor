import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'models/user.dart';
import 'services/api_service.dart';
import 'user_manager.dart';
import 'xunji_visual_system.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _bioController = TextEditingController();
  bool _saving = false;
  String? _error;
  String? _loadedUserId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = context.watch<UserManager>().currentUser;
    if (user?.id != _loadedUserId) {
      _loadedUserId = user?.id;
      _usernameController.text = user?.username ?? '';
      _emailController.text = user?.email ?? '';
      _bioController.text = user?.bio ?? '';
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final manager = Provider.of<UserManager>(context, listen: false);
    final user = manager.currentUser;
    if (user == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await ApiService.updateUser(user.copyWith(
        username: _usernameController.text.trim(),
        email: _emailController.text.trim(),
        bio: _bioController.text.trim(),
      ));
      manager.updateUser(updated);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('个人信息已保存')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<UserManager>();
    final user = manager.currentUser;
    return XunJiScaffold(
      title: '个人信息',
      subtitle: '资料保存在后端数据库',
      child: user == null
          ? _buildGuestCard()
          : SingleChildScrollView(
              child: Column(
                children: [
                  FrostCard(
                    child: Row(
                      children: [
                        _buildAvatar(user),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.username.isEmpty ? '未命名用户' : user.username,
                                style: const TextStyle(
                                    color: XunJiColors.ink,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 4),
                              Text(user.email,
                                  style: const TextStyle(
                                      color: XunJiColors.subText)),
                              if ((user.createdAt ?? '').isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text('注册时间：${user.createdAt}',
                                    style: const TextStyle(
                                        color: XunJiColors.subText,
                                        fontSize: 12)),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Form(
                    key: _formKey,
                    child: FrostCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          XunJiFormField(
                            controller: _usernameController,
                            label: '用户名',
                            icon: Icons.person_rounded,
                            validator: (value) =>
                                (value == null || value.trim().isEmpty)
                                    ? '请输入用户名'
                                    : null,
                          ),
                          const SizedBox(height: 14),
                          XunJiFormField(
                            controller: _emailController,
                            label: '邮箱',
                            icon: Icons.email_rounded,
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return '请输入邮箱';
                              }
                              if (!value.contains('@')) return '邮箱格式不正确';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          XunJiFormField(
                            controller: _bioController,
                            label: '个性签名',
                            icon: Icons.notes_rounded,
                            maxLines: 3,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!,
                                style: const TextStyle(
                                    color: XunJiColors.coral, fontSize: 12)),
                          ],
                          const SizedBox(height: 18),
                          XunJiPrimaryButton(
                            text: _saving ? '保存中...' : '保存修改',
                            icon: _saving ? null : Icons.save_rounded,
                            onPressed: _saving ? null : _save,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  XunJiPrimaryButton(
                    text: '退出登录',
                    icon: Icons.logout_rounded,
                    onPressed: () => _confirmLogout(context),
                  ),
                  const SizedBox(height: 100),
                ],
              ),
            ),
    );
  }

  Widget _buildAvatar(User user) {
    final letter = user.username.isEmpty
        ? '?'
        : user.username.substring(0, 1).toUpperCase();
    return Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [XunJiColors.blue, XunJiColors.cyan]),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
              color: XunJiColors.blue.withOpacity(.25),
              blurRadius: 16,
              offset: const Offset(0, 8)),
        ],
      ),
      child: Text(letter,
          style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w900)),
    );
  }

  Widget _buildGuestCard() {
    return Center(
      child: FrostCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.person_outline_rounded,
                size: 64, color: XunJiColors.blue),
            const SizedBox(height: 12),
            const Text('尚未登录',
                style: TextStyle(
                    color: XunJiColors.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 16),
            XunJiPrimaryButton(
              text: '去登录',
              icon: Icons.login_rounded,
              onPressed: () => Navigator.pushNamed(context, '/login'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmLogout(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定要退出当前账号吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消')),
          TextButton(
            onPressed: () {
              Provider.of<UserManager>(dialogContext, listen: false).logout();
              Navigator.pop(dialogContext);
              Navigator.popUntil(context, (route) => route.isFirst);
            },
            child: const Text('退出'),
          ),
        ],
      ),
    );
  }
}
