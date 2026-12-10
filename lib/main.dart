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

  int get _barIndex {
    if (_index == 0) return 0;
    if (_index == 1) return 2;
    return -1;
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
              onOpenNavigation: () => _pushNavigation(),
              onOpenCapture: _pushCapture,
              onOpenProfile: () => _selectTab(1),
              onOpenBuilding: (id) => _pushNavigation(buildingId: id),
            ),
            const UserHomePage(),
          ],
        ),
      ),
      bottomNavigationBar: XunJiBottomBar(
        currentIndex: _barIndex,
        onSelected: (barIndex) {
          if (barIndex == 0) {
            _selectTab(0);
          } else if (barIndex == 1) {
            Navigator.pushNamed(context, '/history');
          } else {
            _selectTab(1);
          }
        },
      ),
    );
  }
}
