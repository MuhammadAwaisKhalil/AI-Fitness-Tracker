import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'features/auth/screens/auth_screen.dart';
import 'features/auth/services/auth_service.dart';
import 'features/chat/chat_screen.dart';
import 'features/home/home_screen.dart';
import 'features/nutrition/nutrition_screen.dart';
import 'features/workout/screens/history_screen.dart';
import 'providers/chat_provider.dart';
import 'screens/login_transition_screen.dart';
import 'screens/schedule_screen.dart';
import 'widgets/floating_chat_head.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait mode for optimal computer vision pose tracking
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF090C12),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Initialize auth service (checks for existing session)
  await AuthService.instance.init();

  runApp(const AiFitnessTrackerApp());
}

class AiFitnessTrackerApp extends StatelessWidget {
  const AiFitnessTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ChatProvider(),
      child: MaterialApp(
        title: 'AI Fitness Tracker',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF090C12),
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFF00E5FF),
            secondary: Color(0xFF76FF03),
            surface: Color(0xFF131824),
            background: Color(0xFF090C12),
          ),
          useMaterial3: true,
        ),
        // AuthScreen is the initial route. On success it pushes '/transition'.
        initialRoute: '/auth',
        routes: {
          '/auth': (_) => const AuthScreen(),
          '/transition': (_) => const LoginTransitionScreen(child: MainShell()),
          '/home': (_) => const MainShell(),
        },
      ),
    );
  }
}

/// Root application shell providing bottom navigation between
/// Home, Analytics, Nutrition, Schedule, and AI Coach, plus the global
/// movable [FloatingChatHead] overlay over non-chat screens.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;

  static const int _chatTabIndex = 4;

  final List<Widget> _screens = const [
    HomeScreen(),
    HistoryScreen(),
    NutritionScreen(),
    ScheduleScreen(),
    ChatScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          body: IndexedStack(
            index: _currentIndex,
            children: _screens,
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                top: BorderSide(color: theme.dividerColor, width: 0.8),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.4),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SafeArea(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4.0),
                child: BottomNavigationBar(
                  currentIndex: _currentIndex,
                  onTap: (index) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _currentIndex = index;
                    });
                  },
                  type: BottomNavigationBarType.fixed,
                  backgroundColor: Colors.transparent,
                  selectedItemColor: colorScheme.primary,
                  unselectedItemColor: colorScheme.onSurface.withOpacity(0.45),
                  selectedFontSize: 11,
                  unselectedFontSize: 11,
                  selectedLabelStyle:
                      const TextStyle(fontWeight: FontWeight.bold),
                  elevation: 0,
                  items: [
                    BottomNavigationBarItem(
                      icon: const Icon(Icons.dashboard_rounded),
                      activeIcon: Icon(Icons.dashboard_rounded,
                          color: colorScheme.primary),
                      label: 'Home',
                    ),
                    BottomNavigationBarItem(
                      icon: const Icon(Icons.bar_chart_rounded),
                      activeIcon: Icon(Icons.bar_chart_rounded,
                          color: colorScheme.primary),
                      label: 'Analytics',
                    ),
                    BottomNavigationBarItem(
                      icon: const Icon(Icons.restaurant_menu_rounded),
                      activeIcon: Icon(Icons.restaurant_menu_rounded,
                          color: colorScheme.primary),
                      label: 'Nutrition',
                    ),
                    BottomNavigationBarItem(
                      icon: const Icon(Icons.calendar_month_rounded),
                      activeIcon: Icon(Icons.calendar_month_rounded,
                          color: colorScheme.primary),
                      label: 'Schedule',
                    ),
                    BottomNavigationBarItem(
                      icon: const Icon(Icons.psychology_rounded),
                      activeIcon: Icon(Icons.psychology_rounded,
                          color: colorScheme.primary),
                      label: 'AI Coach',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_currentIndex != _chatTabIndex) const FloatingChatHead(),
      ],
    );
  }
}
