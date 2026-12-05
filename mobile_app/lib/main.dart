import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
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

  SystemChrome.setSystemUIOverlayStyle(AppTheme.systemOverlay);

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
        theme: AppTheme.dark,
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

  static const List<_NavItem> _navItems = [
    _NavItem(Icons.home_rounded, 'Home'),
    _NavItem(Icons.insights_rounded, 'Progress'),
    _NavItem(Icons.restaurant_rounded, 'Nutrition'),
    _NavItem(Icons.calendar_month_rounded, 'Plan'),
    _NavItem(Icons.auto_awesome_rounded, 'Coach'),
  ];

  late final List<Widget> _screens = [
    HomeScreen(onNavigate: _selectTab),
    const HistoryScreen(),
    const NutritionScreen(),
    const ScheduleScreen(),
    const ChatScreen(),
  ];

  void _selectTab(int index) {
    if (index == _currentIndex) return;
    HapticFeedback.selectionClick();
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.background,
          body: IndexedStack(
            index: _currentIndex,
            children: _screens,
          ),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: AppColors.background,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Row(
                  children: [
                    for (var i = 0; i < _navItems.length; i++)
                      Expanded(
                        child: _NavButton(
                          item: _navItems[i],
                          selected: i == _currentIndex,
                          onTap: () => _selectTab(i),
                        ),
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

class _NavItem {
  final IconData icon;
  final String label;
  const _NavItem(this.icon, this.label);
}

/// Bottom-nav entry: the active tab gets a lime pill behind its icon.
class _NavButton extends StatelessWidget {
  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: selected ? 52 : 40,
              height: 32,
              decoration: BoxDecoration(
                color: selected ? AppColors.lime : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Icon(
                item.icon,
                size: 22,
                color: selected ? AppColors.onLime : AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? AppColors.textPrimary : AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
