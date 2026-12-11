import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'models/user.dart';
import 'user_manager.dart';
import 'xunji_visual_system.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  @override
  void dispose() { _usernameController.dispose(); _emailController.dispose(); _passwordController.dispose(); _confirmPasswordController.dispose(); super.dispose(); }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    final userManager = Provider.of<UserManager>(context, listen: false);
    final success = await userManager.register(User(username: _usernameController.text.trim(), email: _emailController.text.trim()), _passwordController.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(success ? '注册成功' : (userManager.lastError ?? '注册失败，请重试'))));
    if (success) {
      Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userManager = Provider.of<UserManager>(context);
    return XunJiScaffold(
      title: '创建账号',
      subtitle: '开始记录你的空间足迹',
      child: Center(
        child: SingleChildScrollView(
          child: FrostCard(
            padding: const EdgeInsets.all(22),
            child: Form(
              key: _formKey,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.person_add_alt_1_rounded, size: 72, color: XunJiColors.blue),
                const SizedBox(height: 22),
                XunJiFormField(controller: _usernameController, label: '用户名', icon: Icons.person_rounded, validator: (v) => (v == null || v.isEmpty) ? '请输入用户名' : null),
                const SizedBox(height: 16),
                XunJiFormField(controller: _emailController, label: '邮箱', icon: Icons.email_rounded, validator: (v) => (v == null || v.isEmpty) ? '请输入邮箱' : null),
                const SizedBox(height: 16),
                XunJiFormField(controller: _passwordController, label: '密码', icon: Icons.lock_rounded, obscureText: true, validator: (v) => (v == null || v.length < 6) ? '密码至少6位' : null),
                const SizedBox(height: 16),
                XunJiFormField(controller: _confirmPasswordController, label: '确认密码', icon: Icons.verified_user_rounded, obscureText: true, validator: (v) => v != _passwordController.text ? '两次输入的密码不一致' : null),
                const SizedBox(height: 24),
                XunJiPrimaryButton(text: userManager.isLoading ? '注册中...' : '注册', icon: Icons.check_circle_rounded, onPressed: userManager.isLoading ? null : _register),
                const SizedBox(height: 16),
                TextButton(onPressed: () => Navigator.pushReplacementNamed(context, '/login'), child: const Text('已有账号？去登录', style: TextStyle(color: XunJiColors.blue, fontWeight: FontWeight.w800))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
