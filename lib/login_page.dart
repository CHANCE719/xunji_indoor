import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'user_manager.dart';
import 'xunji_visual_system.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() { _emailController.dispose(); _passwordController.dispose(); super.dispose(); }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) return;
    final userManager = Provider.of<UserManager>(context, listen: false);
    final success = await userManager.login(_emailController.text.trim(), _passwordController.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(success ? '登录成功' : (userManager.lastError ?? '登录失败，请检查邮箱和密码'))));
    if (success) {
      Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userManager = Provider.of<UserManager>(context);
    return XunJiScaffold(
      title: '欢迎回来',
      subtitle: '登录后同步你的空间记忆',
      child: Center(
        child: SingleChildScrollView(
          child: FrostCard(
            padding: const EdgeInsets.all(22),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _LoginLogo(),
                  const SizedBox(height: 28),
                  XunJiFormField(controller: _emailController, label: '邮箱', icon: Icons.email_rounded, validator: (v) => (v == null || v.isEmpty) ? '请输入邮箱' : null),
                  const SizedBox(height: 16),
                  XunJiFormField(controller: _passwordController, label: '密码', icon: Icons.lock_rounded, obscureText: true, validator: (v) => (v == null || v.isEmpty) ? '请输入密码' : null),
                  const SizedBox(height: 24),
                  XunJiPrimaryButton(text: userManager.isLoading ? '登录中...' : '登录', icon: Icons.login_rounded, onPressed: userManager.isLoading ? null : _submitForm),
                  const SizedBox(height: 16),
                  TextButton(onPressed: () => Navigator.pushNamed(context, '/register'), child: const Text('还没有账号？立即注册', style: TextStyle(color: XunJiColors.blue, fontWeight: FontWeight.w800))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginLogo extends StatelessWidget {
  const _LoginLogo();
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Container(width: 88, height: 88, decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [XunJiColors.blue, XunJiColors.cyan]), boxShadow: [BoxShadow(color: XunJiColors.blue.withOpacity(.25), blurRadius: 22, offset: const Offset(0, 10))]), child: const Icon(Icons.near_me_rounded, color: Colors.white, size: 42)),
      const SizedBox(height: 14),
      const Text('寻迹', style: TextStyle(color: XunJiColors.ink, fontSize: 30, fontWeight: FontWeight.w900)),
    ]);
  }
}
