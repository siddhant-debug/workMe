import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/workout_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late int planId;
  late List<Exercise> all;
  late Exercise bench; // first in the plan
  late Exercise incline; // second in the plan
  late Exercise dumbbell; // not in the plan

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    all = await db.catalogue();
    bench = all.firstWhere((e) => e.name == 'Barbell bench press');
    incline = all.firstWhere((e) => e.name == 'Incline barbell bench press');
    dumbbell = all.firstWhere((e) => e.name == 'Dumbbell bench press');
    planId = await db.createPlan('Push', [bench.id, incline.id]);
  });
  tearDown(() => db.close());

  Future<void> wait(WidgetTester t) =>
      t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

  Future<void> settle(WidgetTester t) async {
    await wait(t);
    await t.pumpAndSettle();
  }

  Future<void> pumpScreen(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 8000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: WorkoutScreen(planId: planId),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> previousSession(Exercise e, List<(double, int)> sets) async {
    final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
    for (final s in sets) {
      await db.logSet(w, e.id, s.$1, s.$2, DateTime(2026, 12, 1));
    }
  }

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  group('rest timer setting', () {
    testWidgets('on by default', (t) async {
      await pumpScreen(t);
      expect(find.text('Rest ready'), findsOneWidget);
    });

    testWidgets('off hides the rest count but keeps Next', (t) async {
      await db.putSetting('restTimer', 'off');
      await pumpScreen(t);
      expect(find.text('Rest ready'), findsNothing);
      expect(find.byIcon(Icons.timer_outlined), findsNothing);
      expect(find.text('Next: ${incline.name}'), findsOneWidget);
    });

    testWidgets('off: logging a set shows no rest time', (t) async {
      await db.putSetting('restTimer', 'off');
      await pumpScreen(t);
      await t.tap(find.text('Log set 1'));
      await settle(t);
      expect(find.textContaining('Rest '), findsNothing);
    });
  });

  group('Use last', () {
    setUpAll(loadAppFont);

    /// What the button says.
    String label(WidgetTester t) => t
        .widget<Text>(
          find.descendant(
            of: find.byKey(const Key('same-as-last')),
            matching: find.byType(Text),
          ),
        )
        .data!;

    Future<void> logSet(WidgetTester t, int number) async {
      await t.tap(find.text('Log set $number'));
      await settle(t);
    }

    testWidgets('is not offered without history', (t) async {
      await pumpScreen(t);
      expect(find.byKey(const Key('same-as-last')), findsNothing);
    });

    testWidgets('names the set that a tap fills in', (t) async {
      await previousSession(bench, [(60, 10), (60, 9), (57.5, 8)]);
      await pumpScreen(t);
      expect(label(t), 'Use last: 60×10');
      expect(find.text('Same as last time'), findsNothing);

      // The steppers do not change what is offered.
      await t.tap(find.byTooltip('Weight up'));
      await t.pump();
      expect(label(t), 'Use last: 60×10');

      await logSet(t, 1);
      expect(label(t), 'Use last: 60×9');
      await logSet(t, 2);
      expect(label(t), 'Use last: 57.5×8');
      // Past last time's final set.
      await logSet(t, 3);
      expect(label(t), 'Use last: 57.5×8');
      await t.tap(find.byTooltip('Weight up'));
      await t.tap(find.byKey(const Key('same-as-last')));
      await t.pump();
      expect(textOf(t, 'weight-value'), '57.5');
      expect(textOf(t, 'reps-value'), '8');
    });

    testWidgets('goes back a set when a logged set is deleted', (t) async {
      await previousSession(bench, [(60, 10), (55, 9)]);
      await pumpScreen(t);
      await logSet(t, 1);
      expect(label(t), 'Use last: 55×9');
      await t.tap(find.byKey(const Key('set-1-row')));
      await t.pump();
      await t.tap(find.text('Delete set 1'));
      await settle(t);
      expect(label(t), 'Use last: 60×10');
    });

    testWidgets('a bodyweight exercise reads BW, or the added weight', (
      t,
    ) async {
      final pullUps = all.firstWhere((e) => e.name == 'Pull-ups');
      planId = await db.createPlan('Pull', [pullUps.id]);
      await previousSession(pullUps, [(0, 8), (10, 6)]);
      await pumpScreen(t);
      expect(label(t), 'Use last: BW×8');
      await logSet(t, 1);
      expect(label(t), 'Use last: +10×6');
    });

    for (final size in phones) {
      for (final scale in textScales) {
        testWidgets('a long set fits ${size.width.toInt()}×'
            '${size.height.toInt()} at $scale', (t) async {
          await previousSession(bench, [(102.5, 12)]);
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          await t.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWith((ref) => db),
                timersEnabledProvider.overrideWithValue(false),
              ],
              child: MaterialApp(
                theme: buildTheme(),
                builder: (context, app) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: app!,
                ),
                home: WorkoutScreen(planId: planId),
              ),
            ),
          );
          await settle(t);
          final button = find.byKey(const Key('same-as-last'));
          expect(label(t), 'Use last: 102.5×12');
          expectInside(t, button, size);
          expect(t.getSize(button).height, greaterThanOrEqualTo(44));
          expect(t.takeException(), isNull);
        });
      }
    }

    testWidgets('puts last time\'s numbers for the set being done', (t) async {
      await previousSession(bench, [(60, 10), (60, 9), (57.5, 8)]);
      await pumpScreen(t);

      // Move the steppers away from whatever the target put there.
      await t.tap(find.byTooltip('Weight up'));
      await t.tap(find.byTooltip('Reps up'));
      await t.tap(find.byTooltip('Reps up'));
      await t.pump();

      await t.tap(find.byKey(const Key('same-as-last')));
      await t.pump();
      expect(textOf(t, 'weight-value'), '60');
      expect(textOf(t, 'reps-value'), '10');

      // After set 1 is logged it follows the next set of last time.
      await t.tap(find.text('Log set 1'));
      await settle(t);
      await t.tap(find.byKey(const Key('same-as-last')));
      await t.pump();
      expect(textOf(t, 'weight-value'), '60');
      expect(textOf(t, 'reps-value'), '9');

      await t.tap(find.text('Log set 2'));
      await settle(t);
      await t.tap(find.byKey(const Key('same-as-last')));
      await t.pump();
      expect(textOf(t, 'weight-value'), '57.5');
      expect(textOf(t, 'reps-value'), '8');
    });

    testWidgets('past the last set it repeats the last one', (t) async {
      await previousSession(bench, [(40, 12)]);
      await pumpScreen(t);
      for (var i = 1; i <= 2; i++) {
        await t.tap(find.text('Log set $i'));
        await settle(t);
      }
      await t.tap(find.byTooltip('Weight up'));
      await t.pump();
      await t.tap(find.byKey(const Key('same-as-last')));
      await t.pump();
      expect(textOf(t, 'weight-value'), '40');
      expect(textOf(t, 'reps-value'), '12');
    });

    testWidgets('is hidden while a logged set is being edited', (t) async {
      await previousSession(bench, [(60, 10)]);
      await pumpScreen(t);
      await t.tap(find.text('Log set 1'));
      await settle(t);
      await t.tap(find.byKey(const Key('set-1-row')));
      await t.pump();
      expect(find.byKey(const Key('same-as-last')), findsNothing);
    });
  });

  group('Swap exercise', () {
    Future<void> openSwap(WidgetTester t) async {
      await t.tap(find.byKey(const Key('exercise-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('Swap exercise'));
      await settle(t);
    }

    testWidgets('replaces the exercise for this workout only', (t) async {
      await pumpScreen(t);
      await openSwap(t);
      expect(find.text('Swap ${bench.name}'), findsOneWidget);

      await t.tap(find.byKey(Key('swap-${dumbbell.id}')));
      await settle(t);

      expect(find.text(dumbbell.name), findsOneWidget);
      expect(find.text(bench.name), findsNothing);
      // Still two exercises, and the plan itself is unchanged.
      expect(find.text('Exercise 1 of 2'), findsOneWidget);
      final inPlan = await t.runAsync(() => db.exercisesOfPlan(planId));
      expect(inPlan!.map((e) => e.name), [bench.name, incline.name]);
    });

    testWidgets('can change the plan too', (t) async {
      await pumpScreen(t);
      await openSwap(t);
      await t.tap(find.byKey(const Key('swap-update-plan')));
      await t.pump();
      await t.tap(find.byKey(Key('swap-${dumbbell.id}')));
      await settle(t);

      final inPlan = await t.runAsync(() => db.exercisesOfPlan(planId));
      expect(inPlan!.map((e) => e.name), [dumbbell.name, incline.name]);
    });

    testWidgets('does not offer exercises already in the workout', (t) async {
      await pumpScreen(t);
      await openSwap(t);
      expect(find.byKey(Key('swap-${bench.id}')), findsNothing);
      expect(find.byKey(Key('swap-${incline.id}')), findsNothing);
      expect(find.byKey(Key('swap-${dumbbell.id}')), findsOneWidget);
    });

    testWidgets('the search narrows the list', (t) async {
      await pumpScreen(t);
      await openSwap(t);
      await t.enterText(find.byKey(const Key('swap-search')), 'smith');
      await t.pump();
      expect(find.text('Smith machine bench press'), findsOneWidget);
      expect(find.byKey(Key('swap-${dumbbell.id}')), findsNothing);

      await t.enterText(find.byKey(const Key('swap-search')), 'zzzz');
      await t.pump();
      expect(find.text('No exercise matches.'), findsOneWidget);
    });

    testWidgets('can show every day, not only the same one', (t) async {
      await pumpScreen(t);
      await openSwap(t);
      expect(find.text('Lat pulldown'), findsNothing);
      await t.tap(find.byKey(const Key('swap-same-group')));
      await t.pump();
      await t.enterText(find.byKey(const Key('swap-search')), 'lat pulldown');
      await t.pump();
      expect(find.text('Lat pulldown'), findsOneWidget);
    });

    testWidgets('the new exercise brings its own history', (t) async {
      await t.runAsync(() => previousSession(dumbbell, [(30, 12)]));
      await pumpScreen(t);
      await openSwap(t);
      await t.tap(find.byKey(Key('swap-${dumbbell.id}')));
      await settle(t);
      expect(find.text('Last time'), findsOneWidget);
      expect(find.byKey(const Key('same-as-last')), findsOneWidget);
    });

    testWidgets('is not possible after the first set', (t) async {
      await pumpScreen(t);
      await t.tap(find.text('Log set 1'));
      await settle(t);
      await t.tap(find.byKey(const Key('exercise-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('Swap (only before the first set)'));
      await settle(t);
      expect(find.text('Swap ${bench.name}'), findsNothing);
    });

    testWidgets('sets logged after a swap belong to the new exercise', (
      t,
    ) async {
      await pumpScreen(t);
      await openSwap(t);
      await t.tap(find.byKey(Key('swap-${dumbbell.id}')));
      await settle(t);
      await t.tap(find.text('Log set 1'));
      await settle(t);

      final workouts = await t.runAsync(() => db.history());
      final logged = workouts!.single.exercises.single;
      expect(logged.exercise.name, dumbbell.name);
      expect(logged.sets.length, 1);
    });
  });
}
