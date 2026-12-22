import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/services/notification_service.dart';
import 'core/storage/local_database.dart';
import 'core/storage/plan_store.dart';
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
  await NotificationService.instance.init();

  runApp(const AiFitnessTrackerApp());
}

class AiFitnessTrackerApp extends StatelessWidget {
  const AiFitnessTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ChatProvider(),
      child: MaterialApp(
        title: 'FitCheck',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        builder: (context, child) {
          // Keep very large accessibility font sizes from breaking layouts,
          // and let a tap on empty space close the keyboard on every screen.
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: media.textScaler.clamp(
                minScaleFactor: 0.85,
                maxScaleFactor: 1.3,
              ),
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: child,
            ),
          );
        },
        // Skip the login screen when a still-valid session is stored.
        // On login success AuthScreen pushes '/transition'.
        initialRoute:
            AuthService.instance.hasValidSession ? '/home' : '/auth',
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

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _currentIndex = 0;

  static const int _chatTabIndex = 4;

  static const List<_NavItem> _navItems = [
    _NavItem(Icons.home_rounded, 'Home'),
    _NavItem(Icons.insights_rounded, 'Progress'),
    _NavItem(Icons.restaurant_rounded, 'Nutrition'),
    _NavItem(Icons.calendar_month_rounded, 'Plan'),
    _NavItem(Icons.auto_awesome_rounded, 'Coach'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.instance.pendingRoutePayload
        .addListener(_onNotificationTap);
    LocalDatabase.instance.revision.addListener(_rescheduleNotifications);
    PlanStore.instance.revision.addListener(_rescheduleNotifications);
    _onNotificationTap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.pendingRoutePayload
        .removeListener(_onNotificationTap);
    LocalDatabase.instance.revision.removeListener(_rescheduleNotifications);
    PlanStore.instance.revision.removeListener(_rescheduleNotifications);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotificationService.instance.rescheduleAll();
    }
  }

  void _rescheduleNotifications() {
    NotificationService.instance.rescheduleAll();
  }

  void _onNotificationTap() {
    final payload = NotificationService.instance.pendingRoutePayload.value;
    if (payload == null) return;
    NotificationService.instance.pendingRoutePayload.value = null;
    if (!mounted) return;
    if (payload == 'plan') {
      _selectTab(3);
    } else if (payload == 'progress') {
      _selectTab(1);
    }
  }

  Widget _buildScreen(int index) {
    switch (index) {
      case 0:
        return HomeScreen(onNavigate: _selectTab);
      case 1:
        return const HistoryScreen();
      case 2:
        return const NutritionScreen();
      case 3:
        return const ScheduleScreen();
      default:
        return const ChatScreen();
    }
  }

  void _selectTab(int index) {
    if (index == _currentIndex) return;
    HapticFeedback.selectionClick();
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    // Android back from another tab returns to Home before leaving the app.
    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _selectTab(0);
      },
      child: Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.background,
          body: _LazyFadeTabs(
            index: _currentIndex,
            count: _navItems.length,
            builder: _buildScreen,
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
      ),
    );
  }
}

/// Tab host that builds each tab the first time it is opened (so startup only
/// builds Home), keeps visited tabs alive like an IndexedStack, pauses
/// animations in hidden tabs, and fades the selected tab in.
class _LazyFadeTabs extends StatefulWidget {
  final int index;
  final int count;
  final Widget Function(int index) builder;

  const _LazyFadeTabs({
    required this.index,
    required this.count,
    required this.builder,
  });

  @override
  State<_LazyFadeTabs> createState() => _LazyFadeTabsState();
}

class _LazyFadeTabsState extends State<_LazyFadeTabs>
    with SingleTickerProviderStateMixin {
  late final List<Widget?> _tabs = List<Widget?>.filled(widget.count, null);
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final Animation<double> _opacity =
      CurvedAnimation(parent: _fade, curve: Curves.easeOut);

  @override
  void didUpdateWidget(_LazyFadeTabs old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _tabs[widget.index] ??= widget.builder(widget.index);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.count; i++)
          if (_tabs[i] != null)
            Offstage(
              offstage: i != widget.index,
              child: TickerMode(
                enabled: i == widget.index,
                // Always wrapped the same way so a tab keeps its state when
                // it is hidden and shown again.
                child: FadeTransition(
                  opacity: i == widget.index ? _opacity : kAlwaysCompleteAnimation,
                  child: _tabs[i],
                ),
              ),
            ),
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
