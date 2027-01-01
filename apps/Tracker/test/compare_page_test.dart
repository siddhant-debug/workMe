import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/compare_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  final now = DateTime(2026, 12, 30, 18); // a Wednesday

  WorkoutDetail session(
    int day, {
    String plan = 'Pull day',
    int planId = 1,
    double kg = 100,
    int reps = 10,
    int sets = 1,
  }) {
    final at = DateTime(2026, 12, day, 9);
    return (
      workout: Workout(
        id: day,
        planId: planId,
        startedAt: at,
        endedAt: at.add(const Duration(hours: 1)),
      ),
      planName: plan,
      exercises: [
        (
          exercise: const Exercise(
            id: 1,
            name: 'Curl',
            category: 'pull',
            muscle: 'Biceps',
            equipment: 'Dumbbell',
            isCustom: false,
          ),
          sets: [
            for (var i = 0; i < sets; i++)
              SetEntry(
                id: day * 100 + i,
                workoutId: day,
                exerciseId: 1,
                setIndex: i,
                weightKg: kg,
                reps: reps,
                createdAt: at,
              ),
          ],
        ),
      ],
    );
  }

  final monday = session(21, kg: 100);
  final legs = session(25, plan: 'Legs', planId: 2, kg: 300);
  final today = session(28, kg: 150, reps: 8);

  Finder key(String k) => find.byKey(Key(k));
  String textOf(WidgetTester t, String k) => t.widget<Text>(key(k)).data!;

  testWidgets('workouts: heading, change and the sets line', (t) async {
    await pumpOn(
      t,
      CompareScreen(first: monday, second: today, now: now),
    );
    expect(find.text('Pull day, total volume'), findsOneWidget);
    expect(textOf(t, 'compare-change'), '+20%');
    expect(textOf(t, 'compare-line'), '2 reps fewer, at heavier weights');
    expect(find.text('Volume 1,000 → 1,200 kg (+20%)'), findsOneWidget);
    // Nothing to switch to was given.
    expect(key('compare-switch'), findsNothing);
  });

  testWidgets('different plans are only a total', (t) async {
    await pumpOn(t, CompareScreen(first: legs, second: today, now: now));
    expect(find.text('Total volume'), findsOneWidget);
  });

  testWidgets('two deleted plans are not one plan', (t) async {
    WorkoutDetail lost(int day) => (
      workout: Workout(
        id: day,
        startedAt: DateTime(2026, 12, day, 9),
        endedAt: DateTime(2026, 12, day, 10),
      ),
      planName: null,
      exercises: session(day).exercises,
    );
    await pumpOn(t, CompareScreen(first: lost(21), second: lost(28), now: now));
    expect(find.text('Total volume'), findsOneWidget);
    expect(find.textContaining('Workout, total'), findsNothing);
  });

  testWidgets('a change that rounds to 0% has no colour', (t) async {
    await pumpOn(
      t,
      CompareScreen(
        first: session(21, kg: 100),
        second: session(28, kg: 100.25),
        now: now,
      ),
    );
    final big = t.widget<Text>(key('compare-change'));
    expect(big.data, '0%');
    expect(big.style!.color, Tokens.onHero);
  });

  testWidgets('the switch opens this week against last week', (t) async {
    await pumpOn(
      t,
      CompareScreen(
        first: monday,
        second: today,
        sessions: [monday, legs, today],
        now: now,
      ),
      size: const Size(390, 2000),
    );
    await t.tap(key('compare-weeks'));
    await t.pumpAndSettle();
    expect(find.text('Monday to Wednesday'), findsOneWidget);
    // Friday's legs are past today's weekday.
    expect(textOf(t, 'compare-change'), '+20%');
    expect(textOf(t, 'compare-line'), '1 session in both weeks');
    expect(key('compare-plan-Pull day'), findsOneWidget);
    expect(find.text('Still to come'), findsOneWidget);
    expect(
      find.descendant(of: key('compare-to-come-Legs'), matching: find.text('3,000 kg')),
      findsOneWidget,
    );
    expect(key('compare-exercise-1'), findsNothing);
    await t.tap(key('compare-workouts'));
    await t.pumpAndSettle();
    expect(key('compare-exercise-1'), findsOneWidget);
  });

  testWidgets('weeks first, then the latest workout on its plan', (t) async {
    await pumpOn(
      t,
      CompareScreen.weeks(
        sessions: [monday, legs, today],
        firstWeek: DateTime(2026, 12, 21),
        secondWeek: DateTime(2026, 12, 28),
        now: now,
      ),
      size: const Size(390, 2000),
    );
    await t.tap(key('compare-workouts'));
    await t.pumpAndSettle();
    expect(find.text('Pull day, total volume'), findsOneWidget);
    expect(find.text('Mon 21 Dec'), findsWidgets);
  });

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets('weeks fit ${size.width.toInt()}×${size.height.toInt()} at $text', (
        t,
      ) async {
        await pumpOn(
          t,
          CompareScreen.weeks(
            sessions: [
              session(21, plan: longName),
              session(25, plan: '$longName two', planId: 2),
              session(28, plan: longName),
            ],
            firstWeek: DateTime(2026, 12, 21),
            secondWeek: DateTime(2026, 12, 28),
            now: now,
          ),
          size: size,
          text: text,
        );
        await t.drag(find.byType(Scrollable).first, const Offset(0, -20000));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  }
}
