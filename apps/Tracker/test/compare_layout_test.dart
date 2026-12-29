import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/compare_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  final now = DateTime(2026, 12, 27, 18);

  Exercise exercise(int id, String name) => Exercise(
    id: id,
    name: name,
    category: 'push',
    muscle: 'Chest',
    equipment: 'Dumbbell',
    isCustom: false,
  );

  /// A session on [day] December with seven sets of [kg] × [reps] each.
  WorkoutDetail session(
    int day,
    List<(int, String)> exercises, {
    double kg = 102.5,
    int reps = 12,
    bool finished = true,
  }) {
    final at = DateTime(2026, 12, day, 9);
    return (
      workout: Workout(
        id: day,
        planId: 1,
        startedAt: at,
        endedAt: finished ? at.add(const Duration(hours: 1)) : null,
      ),
      planName: longName,
      exercises: [
        for (final (id, name) in exercises)
          (
            exercise: exercise(id, name),
            sets: [
              for (var i = 0; i < 7; i++)
                SetEntry(
                  id: day * 100 + id * 10 + i,
                  workoutId: day,
                  exerciseId: id,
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

  const both = [(1, longName)];

  Future<void> pump(
    WidgetTester t,
    WorkoutDetail a,
    WorkoutDetail b, {
    Size size = const Size(390, 8000),
    double text = 1,
  }) => pumpOn(
    t,
    CompareScreen(first: a, second: b, now: now),
    size: size,
    text: text,
    padding: const EdgeInsets.only(top: 40),
  );

  Text change(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('compare-change')));

  testWidgets('a gain is a lime percentage', (t) async {
    await pump(t, session(21, both, kg: 100), session(24, both, kg: 150));
    expect(change(t).data, '+50%');
    expect(change(t).style!.color, Tokens.accent);
    expect(find.text('+4,200 kg'), findsOneWidget);
    expect(find.text('8,400 kg'), findsOneWidget);
    expect(find.text('12,600 kg'), findsOneWidget);
  });

  testWidgets('a loss is a blue percentage', (t) async {
    await pump(t, session(21, both, kg: 100), session(24, both, kg: 75));
    expect(change(t).data, '−25%');
    expect(change(t).style!.color, Tokens.down);
  });

  testWidgets('nothing shared is neither, and keeps its note', (t) async {
    await pump(
      t,
      session(21, [(1, 'Bench')], kg: 100),
      session(24, [(2, 'Squat')], kg: 150),
    );
    expect(change(t).data, '+50%');
    expect(change(t).style!.color, Tokens.text);
    expect(
      find.text(
        'No exercises in both workouts, so totals only show how much you did.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Other exercises'), findsNothing);
  });

  testWidgets('only shared exercises: one sentence, no rest', (t) async {
    await pump(t, session(21, both, kg: 100), session(24, both, kg: 150));
    expect(
      find.textContaining('1 exercise in both workouts: +4,200 kg.'),
      findsOneWidget,
    );
    expect(find.textContaining('Other exercises'), findsNothing);
  });

  testWidgets('several shared exercises and the rest', (t) async {
    // Each exercise is 7 sets of 10. Shared: two, each +2.5 kg a rep. Other:
    // one on each side, the newer 2.5 kg heavier.
    await pump(
      t,
      session(21, [(1, 'Bench'), (2, 'Fly'), (3, 'Press')], kg: 100, reps: 10),
      session(24, [(1, 'Bench'), (2, 'Fly'), (4, 'Squat')], kg: 102.5, reps: 10),
    );
    expect(
      find.textContaining('2 exercises in both workouts: +350 kg.'),
      findsOneWidget,
    );
    expect(find.textContaining('Other exercises: +175 kg.'), findsOneWidget);
  });

  testWidgets('a loss and no change are written plainly', (t) async {
    await pump(
      t,
      session(21, [(1, 'Bench'), (2, 'Fly')], kg: 100, reps: 10),
      session(24, [(1, 'Bench')], kg: 100, reps: 10),
    );
    expect(
      find.textContaining('1 exercise in both workouts: 0 kg.'),
      findsOneWidget,
    );
    expect(find.textContaining('Other exercises: −7,000 kg.'), findsOneWidget);
  });

  testWidgets('an older volume of 0 shows the kg change', (t) async {
    await pump(t, session(21, both, kg: 0), session(24, both, kg: 100));
    expect(change(t).data, '+8,400 kg');
    expect(change(t).style!.color, Tokens.accent);
  });

  testWidgets('same exercises, then only on, then exercise vs exercise', (
    t,
  ) async {
    await pump(
      t,
      session(21, [(1, 'Bench'), (2, 'Fly')]),
      session(24, [(1, 'Bench'), (3, 'Squat')]),
    );
    double y(String k) => t.getTopLeft(find.byKey(Key(k))).dy;
    expect(y('compare-exercise-1'), lessThan(y('only-older')));
    expect(y('only-older'), lessThan(y('only-newer')));
    expect(y('only-newer'), lessThan(y('compare-pick')));
  });

  testWidgets('each exercise shows both sessions in dated columns', (t) async {
    await pump(
      t,
      session(21, [(1, 'Bench')], kg: 100, reps: 10),
      session(24, [(1, 'Bench')], kg: 105, reps: 10),
    );
    Finder inCard(String text) => find.descendant(
      of: find.byKey(const Key('compare-exercise-1')),
      matching: find.text(text),
    );
    expect(inCard('Mon 21 Dec'), findsOneWidget);
    expect(inCard('Thu 24 Dec'), findsOneWidget);
    expect(inCard('100 × 10'), findsNWidgets(7));
    expect(inCard('105 × 10'), findsNWidgets(7));
    // The badge and the seven sets.
    expect(inCard('+5 kg'), findsNWidgets(8));
    expect(
      t.getTopLeft(inCard('100 × 10').first).dx,
      lessThan(t.getTopLeft(inCard('105 × 10').first).dx),
    );
  });

  for (final (size, text) in [
    for (final s in phones)
      for (final x in textScales) (s, x),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets('fits ${size.width.toInt()}×${size.height.toInt()} at $text', (
      t,
    ) async {
      await pump(
        t,
        session(21, [(1, longName), (2, 'Fly')], finished: false),
        session(24, [(1, longName), (3, 'Squat')], kg: 100, reps: 10),
        size: size,
        text: text,
      );
      expectInside(t, find.byKey(const Key('compare-change')), size);
      expectTapTarget(t, find.byKey(const Key('compare-back')));
      final list = find.byType(Scrollable).first;
      // The two sentences under the totals.
      for (final line in [
        find.textContaining('1 exercise in both workouts: −1,610 kg.'),
        find.textContaining('Other exercises: −1,610 kg.'),
      ]) {
        await t.scrollUntilVisible(line, 100, scrollable: list);
        expectInside(t, line, size);
        expect(t.takeException(), isNull);
      }
      await t.scrollUntilVisible(
        find.byKey(const Key('compare-exercise-1')),
        200,
        scrollable: list,
      );
      // A set's numbers stay on one line at the normal text size.
      if (text == 1.0) {
        final lines = find.descendant(
          of: find.byType(FittedBox),
          matching: find.text('102.5 × 12'),
        );
        expect(lines, findsWidgets);
        for (var i = 0; i < lines.evaluate().length; i++) {
          expect(t.getSize(lines.at(i)).height, lessThan(32));
        }
      }
      final pick = find.byKey(const Key('pick-older'));
      await t.scrollUntilVisible(pick, 200, scrollable: list);
      await Scrollable.ensureVisible(t.element(pick), alignment: 0.5);
      await t.pumpAndSettle();
      expectTapTarget(t, pick);
      await t.tap(pick);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('pick-item-1')));
      await t.pumpAndSettle();
      await t.drag(list, const Offset(0, -20000));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
