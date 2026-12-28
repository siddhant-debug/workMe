import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plans_view.dart';
import 'package:tracker/ui/workout_screen.dart';

void main() {
  late AppDatabase db;
  late int planId;
  late List<Exercise> picked;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    picked = all.take(2).toList();
    planId = await db.createPlan('Push', picked.map((e) => e.id).toList());
  });
  tearDown(() => db.close());

  Future<void> wait(WidgetTester t) =>
      t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

  Future<void> settle(WidgetTester t) async {
    await wait(t);
    await t.pumpAndSettle();
  }

  /// Timers are off by default: a ticking timer never lets pumpAndSettle end.
  Future<void> pumpScreen(
    WidgetTester t, {
    Widget? home,
    bool timers = false,
    DateTime Function() clock = DateTime.now,
  }) async {
    t.view.physicalSize = const Size(1200, 8000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(timers),
          clockProvider.overrideWithValue(clock),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: home ?? WorkoutScreen(planId: planId),
        ),
      ),
    );
    await wait(t);
    if (timers) {
      await t.pump();
    } else {
      await t.pumpAndSettle();
    }
  }

  Future<void> previousSession(Exercise e, List<(double, int)> sets) async {
    final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
    for (final s in sets) {
      await db.logSet(w, e.id, s.$1, s.$2, DateTime(2026, 12, 1));
    }
  }

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('shows the plan, the exercise and where you are', (t) async {
    await pumpScreen(t);
    expect(find.text('Push'), findsOneWidget);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
    expect(find.text(picked[0].name), findsOneWidget);
    expect(
      find.text('Barbell · upper chest, lower chest'),
      findsOneWidget,
    );
    // Only one exercise at a time.
    expect(find.text(picked[1].name), findsNothing);
  });

  testWidgets('with no history: no target, three empty set rows', (t) async {
    await pumpScreen(t);
    expect(find.text('No history yet'), findsOneWidget);
    expect(find.byKey(const Key('set-1-kg')), findsOneWidget);
    expect(find.byKey(const Key('set-3-kg')), findsOneWidget);
    expect(find.byKey(const Key('set-4-kg')), findsNothing);
    expect(find.text('Log set 1'), findsOneWidget);
  });

  testWidgets('shows today\'s target, last time and the previous column', (
    t,
  ) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 10), (40, 10), (40, 10)]),
    );
    await pumpScreen(t);
    // 3 x 10 reached, so +2.5 kg and back to 8 reps.
    expect(find.text('42.5×8'), findsOneWidget);
    expect(find.text('Last time'), findsOneWidget);
    expect(find.text('40 × 10, 10, 10'), findsOneWidget);
    // One previous set beside each row.
    expect(find.text('Last 40×10'), findsNWidgets(3));
  });

  testWidgets('a missed 3 x 10 keeps the weight and aims for 10', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 10), (40, 9), (40, 8)]),
    );
    await pumpScreen(t);
    expect(find.text('40×10'), findsOneWidget);
  });

  testWidgets('a longer last session gives more rows', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 8), (40, 8), (40, 8), (40, 8)]),
    );
    await pumpScreen(t);
    expect(find.byKey(const Key('set-4-kg')), findsOneWidget);
  });

  testWidgets('logging a set saves it and moves to the next set', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 10), (40, 10), (40, 10)]),
    );
    await pumpScreen(t);
    // The inputs start at the target: 42.5 kg x 8.
    await t.tap(find.text('Log set 1'));
    await settle(t);

    expect(textOf(t, 'set-1-kg'), '42.5');
    expect(textOf(t, 'set-1-reps'), '8');
    expect(find.text('Log set 2'), findsOneWidget);
    expect(find.byKey(const Key('set-1-row')), findsOneWidget);

    final workouts = await t.runAsync(() => db.select(db.workouts).get());
    // The earlier session plus the one just started.
    expect(workouts!.length, 2);
    final saved = await t.runAsync(
      () => db.setsOf(workouts.last.id, picked[0].id),
    );
    expect(saved!.single.weightKg, 42.5);
    expect(saved.single.reps, 8);
  });

  testWidgets('a fourth row appears when the first three are done', (t) async {
    await pumpScreen(t);
    for (var i = 1; i <= 3; i++) {
      await t.tap(find.text('Log set $i'));
      await settle(t);
    }
    expect(find.text('Log set 4'), findsOneWidget);
    expect(find.byKey(const Key('set-4-kg')), findsOneWidget);
  });

  testWidgets('steppers change weight by 2.5 and reps by 1', (t) async {
    await pumpScreen(t);
    await t.tap(find.byTooltip('Weight up'));
    await t.tap(find.byTooltip('Reps up'));
    await t.tap(find.byTooltip('Reps up'));
    await t.tap(find.byTooltip('Reps down'));
    await t.pump();
    expect(textOf(t, 'weight-value'), '2.5');
    expect(textOf(t, 'reps-value'), '9');
    // The current row follows the steppers.
    expect(textOf(t, 'set-1-kg'), '2.5');
    expect(textOf(t, 'set-1-reps'), '9');
  });

  testWidgets('no workout is stored until the first set is logged', (t) async {
    await pumpScreen(t);
    final workouts = await t.runAsync(() => db.select(db.workouts).get());
    expect(workouts, isEmpty);
  });

  testWidgets('tapping a logged set lets you delete it, and nothing is left', (
    t,
  ) async {
    await pumpScreen(t);
    await t.tap(find.text('Log set 1'));
    await settle(t);
    expect(find.text('Log set 2'), findsOneWidget);

    await t.tap(find.byKey(const Key('set-1-row')));
    await settle(t);
    expect(find.text('Update set 1'), findsOneWidget);
    await t.tap(find.text('Delete set 1'));
    await settle(t);

    expect(find.text('Log set 1'), findsOneWidget);
    expect(find.text('Update set 1'), findsNothing);
    expect(await t.runAsync(() => db.select(db.setEntries).get()), isEmpty);
    // The session had no other sets, so it is gone too.
    expect(await t.runAsync(() => db.select(db.workouts).get()), isEmpty);
  });

  testWidgets('tapping a logged set lets you change its weight and reps', (
    t,
  ) async {
    await pumpScreen(t);
    await t.tap(find.text('Log set 1')); // 0 kg x 8
    await settle(t);
    // Set up something different for the next set.
    await t.tap(find.byTooltip('Reps up')); // next set: 9 reps

    await t.tap(find.byKey(const Key('set-1-row')));
    await settle(t);
    // The steppers now hold set 1.
    expect(textOf(t, 'reps-value'), '8');
    await t.tap(find.byTooltip('Weight up'));
    await t.tap(find.byTooltip('Reps up'));
    await t.tap(find.byTooltip('Reps up'));
    await t.tap(find.text('Update set 1'));
    await settle(t);

    expect(textOf(t, 'set-1-kg'), '2.5');
    expect(textOf(t, 'set-1-reps'), '10');
    final saved = (await t.runAsync(() => db.select(db.setEntries).get()))!;
    expect(saved.single.weightKg, 2.5);
    expect(saved.single.reps, 10);
    // Back to logging, with the steppers where they were before the edit.
    expect(find.text('Log set 2'), findsOneWidget);
    expect(textOf(t, 'weight-value'), '0');
    expect(textOf(t, 'reps-value'), '9');
  });

  testWidgets('Cancel leaves an edited set as it was', (t) async {
    await pumpScreen(t);
    await t.tap(find.text('Log set 1'));
    await settle(t);
    await t.tap(find.byKey(const Key('set-1-row')));
    await settle(t);
    await t.tap(find.byTooltip('Reps up'));
    await t.tap(find.text('Cancel'));
    await settle(t);

    expect(textOf(t, 'set-1-reps'), '8');
    expect(find.text('Log set 2'), findsOneWidget);
    final saved = (await t.runAsync(() => db.select(db.setEntries).get()))!;
    expect(saved.single.reps, 8);
  });

  testWidgets('deleting an earlier set renumbers the rest', (t) async {
    await pumpScreen(t);
    await t.tap(find.text('Log set 1'));
    await settle(t);
    await t.tap(find.byTooltip('Reps up'));
    await t.tap(find.text('Log set 2'));
    await settle(t);
    // Set 1 was 8 reps, set 2 was 9 reps.
    await t.tap(find.byKey(const Key('set-1-row')));
    await settle(t);
    await t.tap(find.text('Delete set 1'));
    await settle(t);

    expect(textOf(t, 'set-1-reps'), '9');
    expect(find.text('Log set 2'), findsOneWidget);
    final rows = await t.runAsync(() => db.select(db.setEntries).get());
    expect(rows!.single.setIndex, 1);
    expect(rows.single.reps, 9);
  });

  group('bodyweight exercises', () {
    late int pullUpsPlan;
    late Exercise pullUps;

    setUp(() async {
      pullUps = (await db.catalogue()).firstWhere((e) => e.name == 'Pull-ups');
      pullUpsPlan = await db.createPlan('Pull', [pullUps.id]);
    });

    testWidgets('weight 0 reads BW and the kilos are extra weight', (t) async {
      await pumpScreen(t, home: WorkoutScreen(planId: pullUpsPlan));
      expect(textOf(t, 'weight-value'), 'BW');
      expect(find.text('Extra weight (kg)'), findsOneWidget);

      await t.tap(find.text('Log set 1'));
      await settle(t);
      expect(textOf(t, 'set-1-kg'), 'BW');

      await t.tap(find.byTooltip('Weight up'));
      await t.tap(find.text('Log set 2'));
      await settle(t);
      expect(textOf(t, 'set-2-kg'), '+2.5');
    });

    testWidgets('last time and target use BW wording', (t) async {
      await t.runAsync(() async {
        final w = await db.startWorkout(pullUpsPlan, DateTime(2026, 12, 1));
        for (final r in [10, 10, 10]) {
          await db.logSet(w, pullUps.id, 0, r, DateTime(2026, 12, 1));
        }
      });
      await pumpScreen(t, home: WorkoutScreen(planId: pullUpsPlan));
      expect(find.text('BW × 10, 10, 10'), findsOneWidget);
      // 3 x 10 at bodyweight: add 2.5 kg and restart at 8.
      expect(find.text('+2.5×8'), findsOneWidget);
    });
  });

  testWidgets('Next moves to the following exercise, the last one finishes', (
    t,
  ) async {
    await pumpScreen(t);
    expect(find.text('Next: ${picked[1].name}'), findsOneWidget);
    await t.tap(find.text('Next: ${picked[1].name}'));
    await settle(t);

    expect(find.text('Exercise 2 of 2'), findsOneWidget);
    expect(find.text(picked[1].name), findsOneWidget);
    expect(find.text('Finish'), findsOneWidget);
  });

  testWidgets('what you logged stays when you page back', (t) async {
    await pumpScreen(t);
    await t.tap(find.text('Log set 1'));
    await settle(t);
    await t.tap(find.text('Next: ${picked[1].name}'));
    await settle(t);
    await t.drag(find.byType(PageView), const Offset(800, 0));
    await settle(t);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
    expect(find.text('Log set 2'), findsOneWidget);
  });

  testWidgets('Finish stamps the end time of the workout', (t) async {
    final one = await db.createPlan('One', [picked[0].id]);
    await pumpScreen(t, home: WorkoutScreen(planId: one));
    await t.tap(find.text('Log set 1'));
    await settle(t);
    await t.tap(find.text('Finish'));
    await settle(t);
    expect(find.text('Finish workout?'), findsOneWidget);
    await t.tap(find.byKey(const Key('finish-confirm')));
    await settle(t);
    await t.tap(find.byKey(const Key('finished-done')));
    await settle(t);
    final w = (await t.runAsync(() => db.select(db.workouts).get()))!.single;
    expect(w.endedAt, isNotNull);
  });

  testWidgets('Keep going leaves the workout open', (t) async {
    final one = await db.createPlan('One', [picked[0].id]);
    await pumpScreen(t, home: WorkoutScreen(planId: one));
    await t.tap(find.text('Log set 1'));
    await settle(t);
    await t.tap(find.text('Finish'));
    await settle(t);
    await t.tap(find.byKey(const Key('keep-going')));
    await settle(t);
    expect(find.text('Finish workout?'), findsNothing);
    expect(find.text('Log set 2'), findsOneWidget);
    final w = (await t.runAsync(() => db.select(db.workouts).get()))!.single;
    expect(w.endedAt, isNull);
  });

  testWidgets('leaving with nothing logged asks nothing', (t) async {
    final one = await db.createPlan('One', [picked[0].id]);
    await pumpScreen(t, home: WorkoutScreen(planId: one));
    await t.tap(find.text('Finish'));
    await settle(t);
    expect(find.text('Finish workout?'), findsNothing);
  });

  testWidgets('elapsed and rest timers count up', (t) async {
    var now = DateTime(2026, 12, 23, 18);
    Future<void> pass(int seconds) async {
      now = now.add(Duration(seconds: seconds));
      await t.pump(const Duration(seconds: 1)); // one redraw
    }

    await pumpScreen(t, timers: true, clock: () => now);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('Rest ready'), findsOneWidget);

    await pass(3);
    expect(find.text('00:03'), findsOneWidget);

    await t.tap(find.text('Log set 1'));
    await wait(t);
    await t.pump();
    expect(find.text('Rest 00:00'), findsOneWidget);
    // The phone was locked for 90 s: one redraw later the rest is right.
    await pass(90);
    expect(find.text('Rest 01:30'), findsOneWidget);
    expect(find.text('01:33'), findsOneWidget);

    // Leave the screen so its timers stop.
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('tapping a plan on the Workout tab opens it', (t) async {
    await pumpScreen(t, home: const Scaffold(body: PlansView()));
    await t.tap(find.text('Push'));
    await settle(t);
    expect(find.text(picked[0].name), findsOneWidget);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
  });
}
