import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ai_assistant_page.dart';
import 'capture_page.dart';
import 'config/api_config.dart';
import 'help_page.dart';
import 'history_page.dart';
import 'home_page.dart';
import 'indoor_navigation_page.dart';
import 'login_page.dart';
import 'map_library_page.dart';
import 'privacy_policy_page.dart';
import 'profile_page.dart';
import 'register_page.dart';
import 'settings_page.dart';
import 'theme_manager.dart';
import 'user_home_page.dart';
import 'user_manager.dart';
import 'xunji_visual_system.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiConfig.load();
  final userManager = UserManager();
  await userManager.init();
  runApp(MyApp(userManager: userManager));
}

class MyApp extends StatelessWidget {
  final UserManager userManager;

  const MyApp({super.key, required this.userManager});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeManager()),
        ChangeNotifierProvider.value(value: userManager),
      ],
      child: Consumer<ThemeManager>(
        builder: (context, themeManager, _) {
          return MaterialApp(
            title: '寻迹·室内导航',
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
            initialRoute: '/',
            routes: {
              '/': (context) => const MainScreen(),
              '/login': (context) => const LoginPage(),
              '/register': (context) => const RegisterPage(),
              '/profile': (context) => const ProfilePage(),
              '/settings': (context) => const SettingsPage(),
              '/history': (context) => const HistoryPage(),
              '/help': (context) => const HelpPage(),
              '/assistant': (context) => const AiAssistantPage(),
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
  static const List<int> _tabTargets = [0, 3, 4];

  int _index = 0;
  final GlobalKey<NavigationPageState> _navigationKey =
      GlobalKey<NavigationPageState>();

  void _selectTab(int index) {
    if (index == _index) return;
    setState(() => _index = index);
  }

  void _openBuilding(String buildingId) {
    setState(() => _index = 1);
    _navigationKey.currentState?.openBuilding(buildingId);
  }

  Future<void> _onCaptureUploaded() async {
    await _navigationKey.currentState?.reload();
    if (!mounted) return;
    setState(() => _index = 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: XunJiBackground(
        bgType: XunJiBackgroundType.soft,
        child: IndexedStack(
          index: _index,
          children: [
            HomePage(
              onOpenTab: _selectTab,
              onOpenBuilding: _openBuilding,
            ),
            NavigationPage(key: _navigationKey, onOpenCapture: () => _selectTab(2)),
            CapturePage(onUploaded: _onCaptureUploaded),
            MapLibraryPage(onOpenBuilding: _openBuilding),
            const UserHomePage(),
          ],
        ),
      ),
      bottomNavigationBar: XunJiBottomBar(
        currentIndex: _tabTargets.indexOf(_index),
        onSelected: (barIndex) => _selectTab(_tabTargets[barIndex]),
      ),
    );
  }
}
