import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/features/chat/chat_screen.dart';
import 'package:mobile_app/features/nutrition/nutrition_screen.dart';
import 'package:mobile_app/main.dart';
import 'package:mobile_app/providers/chat_provider.dart';
import 'package:mobile_app/screens/login_transition_screen.dart';
import 'package:mobile_app/screens/schedule_screen.dart';
import 'package:mobile_app/widgets/floating_chat_head.dart';

void main() {
  testWidgets('App boots to AuthScreen', (WidgetTester tester) async {
    await tester.pumpWidget(const AiFitnessTrackerApp());
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Move Better.'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('LoginTransitionScreen fades in child UI',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LoginTransitionScreen(
          child: Scaffold(body: Center(child: Text('Main Dashboard'))),
        ),
      ),
    );

    expect(find.text('Main Dashboard'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.text('Main Dashboard'), findsOneWidget);
  });

  testWidgets('NutritionScreen renders Food, Drinks, and Plan tabs cleanly',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.dark, home: const NutritionScreen()),
    );
    await tester.pump();

    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Drinks'), findsOneWidget);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('Log Food'), findsOneWidget);

    await tester.tap(find.text('Drinks'));
    await tester.pumpAndSettle();
    expect(find.text('Log Drink'), findsOneWidget);

    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    expect(find.text('Generate Nutrition Plan'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Saved Plan (0)'),
      300,
      scrollable: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    );
    expect(find.text('Saved Plan (0)'), findsOneWidget);
    expect(find.text('0/1 used'), findsOneWidget);
  });

  testWidgets('ScheduleScreen renders structured form fields and saved plans',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.dark, home: const ScheduleScreen()),
    );
    await tester.pump();

    expect(find.text('Time slot'), findsOneWidget);
    expect(find.text('Intensity'), findsOneWidget);
    expect(find.text('Equipment available'), findsOneWidget);
    expect(find.text('Generate Plan'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Saved Plans (0)'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Saved Plans (0)'), findsOneWidget);
  });

  testWidgets('ChatScreen and FloatingChatHead share ChatProvider',
      (WidgetTester tester) async {
    final provider = ChatProvider();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Stack(
            children: [
              ChatScreen(),
              FloatingChatHead(),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('AI Coach'), findsOneWidget);
    expect(find.byType(FloatingChatHead), findsOneWidget);
    expect(find.byType(CoachChatView), findsOneWidget);
  });
}
