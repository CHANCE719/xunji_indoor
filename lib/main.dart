import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_assistant_page.dart';
import 'services/api_service.dart';
import 'capture_page.dart';
import 'config/api_config.dart';
import 'help_page.dart';
import 'history_page.dart';
import 'home_page.dart';
import 'indoor_navigation_page.dart';
import 'login_page.dart';
import 'privacy_policy_page.dart';
import 'profile_page.dart';
import 'register_page.dart';
import 'settings_page.dart';
import 'theme_manager.dart';
import 'user_home_page.dart';
import 'user_manager.dart';
import 'miji_visual_system.dart';
import 'widgets/agent_command_sheet.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _migrateLegacyPrefs();
  await ApiConfig.load();
  final userManager = UserManager();
  await userManager.init();
  runApp(MyApp(userManager: userManager));
}

/// 旧版本本地存储键以 xunji_ 开头，项目更名后统一迁移到 miji_ 前缀，
/// 避免升级后丢失登录态、离线缓存、暂存库索引与历史记录。
Future<void> _migrateLegacyPrefs() async {
  final prefs = await SharedPreferences.getInstance();
  final legacyKeys =
      prefs.getKeys().where((key) => key.contains('xunji_')).toList();
  for (final oldKey in legacyKeys) {
    final newKey = oldKey.replaceAll('xunji_', 'miji_');
    if (!prefs.containsKey(newKey)) {
      final value = prefs.get(oldKey);
      if (value is String) {
        await prefs.setString(newKey, value);
      } else if (value is bool) {
        await prefs.setBool(newKey, value);
      } else if (value is int) {
        await prefs.setInt(newKey, value);
      } else if (value is double) {
        await prefs.setDouble(newKey, value);
      } else if (value is List<String>) {
        await prefs.setStringList(newKey, value);
      }
    }
    await prefs.remove(oldKey);
  }
}

class MyApp extends StatefulWidget {
  final UserManager userManager;

  const MyApp({super.key, required this.userManager});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // token 过期/缺失时：清空登录态并跳回登录页
    ApiService.onUnauthorized = () {
      widget.userManager.logout();
      _navigatorKey.currentState
          ?.pushNamedAndRemoveUntil('/login', (_) => false);
    };
  }

  @override
  void dispose() {
    ApiService.onUnauthorized = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeManager()),
        ChangeNotifierProvider.value(value: widget.userManager),
      ],
      child: Consumer<ThemeManager>(
        builder: (context, themeManager, _) {
          return MaterialApp(
            navigatorKey: _navigatorKey,
            title: '觅迹·室内导航',
            theme: ThemeData(
              brightness: Brightness.light,
              primaryColor: const Color(0xFF3C8DFF),
              colorScheme: ColorScheme.fromSwatch(primarySwatch: Colors.blue)
                  .copyWith(secondary: const Color(0xFF7E72FF)),
              fontFamily: 'PingFangSC',
              visualDensity: VisualDensity.adaptivePlatformDensity,
            ),
            darkTheme: ThemeData(
              brightness: Brightness.dark,
              primaryColor: const Color(0xFF3C8DFF),
              colorScheme: const ColorScheme.dark(
                primary: Color(0xFF3C8DFF),
                secondary: Color(0xFF7E72FF),
              ),
              fontFamily: 'PingFangSC',
              visualDensity: VisualDensity.adaptivePlatformDensity,
            ),
            themeMode:
                themeManager.isDarkMode ? ThemeMode.dark : ThemeMode.light,
            initialRoute: widget.userManager.isLoggedIn ? '/' : '/login',
            routes: {
              '/': (context) => const MainScreen(),
              '/login': (context) => const LoginPage(),
              '/register': (context) => const RegisterPage(),
              '/profile': (context) => const ProfilePage(),
              '/settings': (context) => const SettingsPage(),
              '/history': (context) => const HistoryPage(),
              '/help': (context) => const HelpPage(),
              '/assistant': (context) {
                // 首页输入框会把首句提问作为路由参数带进来，进入后自动发送。
                final args = ModalRoute.of(context)?.settings.arguments;
                return AiAssistantPage(
                  initialMessage: args is String ? args : null,
                );
              },
              '/privacy': (context) => const PrivacyPolicyPage(),
            },
          );
        },
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _index = 0;

  void _selectTab(int index) {
    if (index == _index) return;
    setState(() => _index = index);
  }

  void _pushNavigation({String? buildingId}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NavigationPage(
          showBack: true,
          initialBuildingId: buildingId,
          onOpenCapture: _pushCapture,
        ),
      ),
    );
  }

  void _pushCapture() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CapturePage(
          showBack: true,
          onUploaded: _onCaptureUploaded,
        ),
      ),
    );
  }

  void _onCaptureUploaded() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    _pushNavigation();
  }

  int get _barIndex => _index;

  /// 当前页面标识，作为 AI 理解上下文上报。
  String get _pageKey => switch (_index) {
        1 => 'history',
        2 => 'profile',
        _ => 'home',
      };

  /// 全局 AI 入口：任何 Tab 下都能一句话办事。
  void _openAgentCommand() {
    AgentCommandSheet.show(
      context,
      page: _pageKey,
      onOpenPage: _handleOpenPage,
    );
  }

  /// AI 的跳页动作：底部 Tab 直接切换，其余页面走命名路由或现有推页流程。
  void _handleOpenPage(String page) {
    switch (page) {
      case 'home':
        _selectTab(0);
        break;
      case 'history':
        _selectTab(1);
        break;
      case 'profile':
        _selectTab(2);
        break;
      case 'navigation':
        _pushNavigation();
        break;
      case 'capture':
        _pushCapture();
        break;
      case 'assistant':
        Navigator.of(context).pushNamed('/assistant');
        break;
      case 'settings':
        Navigator.of(context).pushNamed('/settings');
        break;
      case 'help':
        Navigator.of(context).pushNamed('/help');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: MijiBackground(
        bgType: MijiBackgroundType.soft,
        child: IndexedStack(
          index: _index,
          children: [
            HomePage(
              onOpenNavigation: () => _pushNavigation(),
              onOpenCapture: _pushCapture,
              onOpenProfile: () => _selectTab(2),
              onOpenBuilding: (id) => _pushNavigation(buildingId: id),
            ),
            const HistoryPage(showBack: false),
            const UserHomePage(),
          ],
        ),
      ),
      bottomNavigationBar: MijiBottomBar(
        currentIndex: _barIndex,
        onSelected: _selectTab,
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openAgentCommand,
        tooltip: 'AI 助手',
        backgroundColor: MijiColors.blue,
        foregroundColor: Colors.white,
        child: const Icon(Icons.auto_awesome),
      ),
    );
  }
}
