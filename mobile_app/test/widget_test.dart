import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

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
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('LoginTransitionScreen fades in child UI', (WidgetTester tester) async {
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

  testWidgets('NutritionScreen has Solids and Liquids tabs', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: NutritionScreen()),
    );
    await tester.pump();

    expect(find.text('Solids (Food)'), findsOneWidget);
    expect(find.text('Liquids (Drinks)'), findsOneWidget);
    expect(find.text('Log Solid Food'), findsOneWidget);

    await tester.tap(find.text('Liquids (Drinks)'));
    await tester.pumpAndSettle();
    expect(find.text('Log Liquid Drink'), findsOneWidget);
  });

  testWidgets('ScheduleScreen renders structured form fields', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ScheduleScreen()),
    );
    await tester.pump();

    expect(find.text('Time Slot'), findsOneWidget);
    expect(find.text('Intensity Level'), findsOneWidget);
    expect(find.text('Equipment Available'), findsOneWidget);
    expect(find.text('Generate Workout Schedule'), findsOneWidget);
  });

  testWidgets('ChatScreen and FloatingChatHead share ChatProvider', (WidgetTester tester) async {
    final provider = ChatProvider();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(
          home: Stack(
            children: [
              ChatScreen(),
              FloatingChatHead(),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('AI Fitness Coach'), findsOneWidget);
    expect(find.byType(FloatingChatHead), findsOneWidget);
    expect(find.byType(CoachChatView), findsOneWidget);
  });
}
