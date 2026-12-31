import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plans_view.dart';
import 'package:tracker/ui/widgets/glass.dart';
import 'package:tracker/ui/widgets/sheen.dart';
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

  String textOf(WidgetTester t, String key) {
    final text = t.widget<Text>(find.byKey(Key(key)));
    return text.data ?? text.textSpan!.toPlainText();
  }

  /// The main button while there is a set to log or update.
  Future<void> log(WidgetTester t) async {
    await t.tap(find.textContaining(RegExp('^Log ')));
    await settle(t);
  }

  Future<void> tapAndSettle(WidgetTester t, Finder f) async {
    await t.tap(f);
    await settle(t);
  }

  final finishButton = find.byKey(const Key('finish-button'));

  testWidgets('shows the plan, the exercise and where you are', (t) async {
    await pumpScreen(t);
    expect(find.text('Push'), findsOneWidget);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
    expect(find.text(picked[0].name), findsOneWidget);
    expect(finishButton, findsOneWidget);
    // Only one exercise at a time.
    expect(find.text(picked[1].name), findsNothing);
  });

  testWidgets('with no history: no target, three empty set rows', (t) async {
    await pumpScreen(t);
    expect(find.text('No history yet'), findsOneWidget);
    expect(textOf(t, 'set-1-value'), 'Now');
    expect(textOf(t, 'set-2-value'), '—');
    expect(textOf(t, 'set-3-value'), '—');
    expect(find.byKey(const Key('set-4-row')), findsNothing);
    expect(find.text('Set 1 of 3'), findsOneWidget);
    expect(find.text('Log 0 kg × 8'), findsOneWidget);
  });

  testWidgets('shows today\'s target and last time beside each row', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 10), (40, 10), (40, 10)]),
    );
    await pumpScreen(t);
    // 3 x 10 reached, so +2.5 kg and back to 8 reps.
    expect(textOf(t, 'target-line'), 'Target 42.5×8 on every set');
    expect(find.text('Last 40×10'), findsNWidgets(3));
    expect(textOf(t, 'set-2-value'), '42.5×8');
    expect(find.text('Log 42.5 kg × 8'), findsOneWidget);
  });

  testWidgets('a missed 3 x 10 keeps the weight and aims for 10', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 10), (40, 9), (40, 8)]),
    );
    await pumpScreen(t);
    expect(textOf(t, 'target-line'), 'Target 40×10 on every set');
  });

  testWidgets('a longer last session gives more rows', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 8), (40, 8), (40, 8), (40, 8)]),
    );
    await pumpScreen(t);
    expect(find.byKey(const Key('set-4-row')), findsOneWidget);
    expect(find.text('Set 1 of 4'), findsOneWidget);
  });

  testWidgets('logging a set saves it and moves to the next set', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 10), (40, 10), (40, 10)]),
    );
    await pumpScreen(t);
    // The inputs start at the target: 42.5 kg x 8.
    await log(t);

    expect(textOf(t, 'set-1-value'), '42.5×8');
    expect(textOf(t, 'set-2-value'), 'Now');
    expect(find.text('Set 2 of 3'), findsOneWidget);

    final workouts = await t.runAsync(() => db.select(db.workouts).get());
    // The earlier session plus the one just started.
    expect(workouts!.length, 2);
    final saved = await t.runAsync(
      () => db.setsOf(workouts.last.id, picked[0].id),
    );
    expect(saved!.single.weightKg, 42.5);
    expect(saved.single.reps, 8);
  });

  testWidgets('a logged set says how it compares with last time', (t) async {
    await t.runAsync(
      () => previousSession(picked[0], [(40, 8), (40, 9), (40, 8)]),
    );
    await pumpScreen(t);
    await log(t); // 40 × 10: two more reps
    expect(textOf(t, 'set-1-note'), '+2 reps');
    await t.tap(find.byTooltip('Reps down'));
    await t.pump();
    await log(t); // 40 × 9: as last time
    expect(textOf(t, 'set-2-note'), 'Same as last time');
    await t.tap(find.byTooltip('Weight down'));
    await t.pump();
    await log(t); // 37.5 kg
    expect(textOf(t, 'set-3-note'), '−2.5 kg, +1 rep');
    final note = t.widget<Text>(find.byKey(const Key('set-3-note')));
    expect(note.style!.color, Tokens.down);
  });

  testWidgets('after the last set: the total, Next and Add a set', (t) async {
    await pumpScreen(t);
    await t.tap(find.byTooltip('Weight up'));
    await t.pump();
    for (var i = 0; i < 3; i++) {
      await log(t);
    }
    expect(find.text('All 3 sets logged'), findsOneWidget);
    expect(textOf(t, 'panel-total'), '60 kg moved');
    expect(find.text('Next exercise'), findsOneWidget);
    expect(find.byKey(const Key('weight-value')), findsNothing);
    expect(find.byKey(const Key('set-4-row')), findsNothing);

    await tapAndSettle(t, find.byKey(const Key('add-set')));
    expect(find.text('Set 4 of 4'), findsOneWidget);
    expect(textOf(t, 'set-4-value'), 'Now');
    expect(textOf(t, 'weight-value'), '2.5');
    await log(t);
    expect(textOf(t, 'panel-total'), '80 kg moved');

    await tapAndSettle(t, find.text('Next exercise'));
    expect(find.text('Exercise 2 of 2'), findsOneWidget);
  });

  testWidgets('each button that changes something can be felt', (t) async {
    final felt = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpScreen(t);

    Future<void> feels(Finder button) async {
      felt.clear();
      await tapAndSettle(t, button);
      expect(felt, ['HapticFeedbackType.lightImpact'], reason: '$button');
    }

    for (final tip in ['Weight up', 'Weight down', 'Reps up', 'Reps down']) {
      await feels(find.byTooltip(tip));
    }
    await log(t);
    await feels(find.byKey(const Key('undo-set')));
    await log(t);
    await tapAndSettle(t, find.byKey(const Key('set-1-row')));
    await feels(find.textContaining(RegExp('^Update to ')));
    await tapAndSettle(t, find.byKey(const Key('set-1-row')));
    await feels(find.text('Cancel'));
    await tapAndSettle(t, find.byKey(const Key('set-1-row')));
    await feels(find.text('Delete set 1'));
    for (var i = 0; i < 3; i++) {
      await log(t);
    }
    await feels(find.byKey(const Key('add-set')));
    await log(t);
    await feels(find.text('Next exercise'));
    expect(find.text('Exercise 2 of 2'), findsOneWidget);
  });

  testWidgets('the Next link can be felt', (t) async {
    final felt = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpScreen(t);
    await tapAndSettle(t, find.byKey(const Key('next-link')));
    expect(felt, ['HapticFeedbackType.lightImpact']);
    expect(find.text('Exercise 2 of 2'), findsOneWidget);
  });

  testWidgets('the panel and its buttons are glassy', (t) async {
    await pumpScreen(t);
    Finder sheenIn(Finder box) =>
        find.descendant(of: box, matching: find.byType(Sheen));
    final panel = t.widget<CustomPaint>(find.byKey(const Key('log-panel')));
    expect(panel.foregroundPainter, isA<GlassEdge>());
    expect(sheenIn(find.byType(FilledButton)), findsOneWidget);
    for (final tip in ['Weight up', 'Weight down', 'Reps up', 'Reps down']) {
      expect(sheenIn(find.byTooltip(tip)), findsOneWidget, reason: tip);
    }
    expect(sheenIn(find.byKey(const Key('finish-button'))), findsOneWidget);
  });

  testWidgets('the last exercise done offers Finish', (t) async {
    final one = await db.createPlan('One', [picked[0].id]);
    await pumpScreen(t, home: WorkoutScreen(planId: one));
    for (var i = 0; i < 3; i++) {
      await log(t);
    }
    // Nothing was lifted, so it counts the reps.
    expect(textOf(t, 'panel-total'), '24 reps');
    expect(find.text('Next exercise'), findsNothing);
    await tapAndSettle(t, find.byKey(const Key('panel-finish')));
    expect(find.text('Finish workout?'), findsOneWidget);
  });

  testWidgets('Undo last set removes it and puts its numbers back', (t) async {
    await pumpScreen(t);
    expect(find.text('Undo last set'), findsNothing);
    await log(t); // 0 × 8
    await t.tap(find.byTooltip('Reps up'));
    await t.pump();
    await log(t); // 0 × 9
    await t.tap(find.byTooltip('Reps up'));
    await t.pump();

    await tapAndSettle(t, find.text('Undo last set'));
    expect(textOf(t, 'set-2-value'), 'Now');
    expect(textOf(t, 'reps-value'), '9');
    final rows = await t.runAsync(() => db.select(db.setEntries).get());
    expect(rows!.single.reps, 8);

    await tapAndSettle(t, find.text('Undo last set'));
    expect(await t.runAsync(() => db.select(db.workouts).get()), isEmpty);
    expect(textOf(t, 'reps-value'), '8');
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
    expect(find.text('Log 2.5 kg × 9'), findsOneWidget);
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
    await log(t);
    expect(find.text('Set 2 of 3'), findsOneWidget);

    await tapAndSettle(t, find.byKey(const Key('set-1-row')));
    expect(find.text('Editing set 1'), findsOneWidget);
    expect(find.text('Update to 0 kg × 8'), findsOneWidget);
    await tapAndSettle(t, find.text('Delete set 1'));

    expect(find.text('Set 1 of 3'), findsOneWidget);
    expect(find.text('Editing set 1'), findsNothing);
    expect(await t.runAsync(() => db.select(db.setEntries).get()), isEmpty);
    // The session had no other sets, so it is gone too.
    expect(await t.runAsync(() => db.select(db.workouts).get()), isEmpty);
  });

  testWidgets('tapping a logged set lets you change its weight and reps', (
    t,
  ) async {
    await pumpScreen(t);
    await log(t); // 0 kg x 8
    // Set up something different for the next set.
    await t.tap(find.byTooltip('Reps up')); // next set: 9 reps

    await tapAndSettle(t, find.byKey(const Key('set-1-row')));
    // The steppers now hold set 1.
    expect(textOf(t, 'reps-value'), '8');
    await t.tap(find.byTooltip('Weight up'));
    await t.tap(find.byTooltip('Reps up'));
    await t.tap(find.byTooltip('Reps up'));
    await t.pump();
    await tapAndSettle(t, find.text('Update to 2.5 kg × 10'));

    expect(textOf(t, 'set-1-value'), '2.5×10');
    final saved = (await t.runAsync(() => db.select(db.setEntries).get()))!;
    expect(saved.single.weightKg, 2.5);
    expect(saved.single.reps, 10);
    // Back to logging, with the steppers where they were before the edit.
    expect(find.text('Set 2 of 3'), findsOneWidget);
    expect(textOf(t, 'weight-value'), '0');
    expect(textOf(t, 'reps-value'), '9');
  });

  testWidgets('Cancel leaves an edited set as it was', (t) async {
    await pumpScreen(t);
    await log(t);
    await tapAndSettle(t, find.byKey(const Key('set-1-row')));
    await t.tap(find.byTooltip('Reps up'));
    await tapAndSettle(t, find.text('Cancel'));

    expect(textOf(t, 'set-1-value'), '0×8');
    expect(find.text('Set 2 of 3'), findsOneWidget);
    final saved = (await t.runAsync(() => db.select(db.setEntries).get()))!;
    expect(saved.single.reps, 8);
  });

  testWidgets('a set can still be edited when all are logged', (t) async {
    await pumpScreen(t);
    for (var i = 0; i < 3; i++) {
      await log(t);
    }
    await tapAndSettle(t, find.byKey(const Key('set-2-row')));
    expect(find.text('Editing set 2'), findsOneWidget);
    await t.tap(find.byTooltip('Reps up'));
    await t.pump();
    await tapAndSettle(t, find.text('Update to 0 kg × 9'));
    expect(textOf(t, 'set-2-value'), '0×9');
    expect(find.text('All 3 sets logged'), findsOneWidget);
  });

  testWidgets('deleting an earlier set renumbers the rest', (t) async {
    await pumpScreen(t);
    await log(t);
    await t.tap(find.byTooltip('Reps up'));
    await t.pump();
    await log(t);
    // Set 1 was 8 reps, set 2 was 9 reps.
    await tapAndSettle(t, find.byKey(const Key('set-1-row')));
    await tapAndSettle(t, find.text('Delete set 1'));

    expect(textOf(t, 'set-1-value'), '0×9');
    expect(find.text('Set 2 of 3'), findsOneWidget);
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
      expect(find.text('extra kg'), findsOneWidget);
      expect(find.text('Log BW × 8'), findsOneWidget);

      await log(t);
      expect(textOf(t, 'set-1-value'), 'BW×8');

      await t.tap(find.byTooltip('Weight up'));
      await t.pump();
      expect(textOf(t, 'weight-value'), '+2.5');
      await log(t);
      expect(textOf(t, 'set-2-value'), '+2.5×8');
    });

    testWidgets('last time and target use BW wording', (t) async {
      await t.runAsync(() async {
        final w = await db.startWorkout(pullUpsPlan, DateTime(2026, 12, 1));
        for (final r in [10, 10, 10]) {
          await db.logSet(w, pullUps.id, 0, r, DateTime(2026, 12, 1));
        }
      });
      await pumpScreen(t, home: WorkoutScreen(planId: pullUpsPlan));
      expect(find.text('Last BW×10'), findsNWidgets(3));
      // 3 x 10 at bodyweight: add 2.5 kg and restart at 8.
      expect(textOf(t, 'target-line'), 'Target +2.5×8 on every set');
    });
  });

  testWidgets('Next moves to the following exercise, the last has none', (
    t,
  ) async {
    await pumpScreen(t);
    await tapAndSettle(t, find.text('Next: ${picked[1].name}'));

    expect(find.text('Exercise 2 of 2'), findsOneWidget);
    expect(find.text(picked[1].name), findsOneWidget);
    expect(find.textContaining('Next'), findsNothing);
  });

  testWidgets('what you logged stays when you page back', (t) async {
    await pumpScreen(t);
    await log(t);
    await tapAndSettle(t, find.text('Next: ${picked[1].name}'));
    await t.drag(find.byType(PageView), const Offset(800, 0));
    await settle(t);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
    expect(find.text('Set 2 of 3'), findsOneWidget);
  });

  testWidgets('Finish stamps the end time of the workout', (t) async {
    await pumpScreen(t);
    await log(t);
    // Finish is in the header on every exercise.
    await tapAndSettle(t, finishButton);
    expect(find.text('Finish workout?'), findsOneWidget);
    await tapAndSettle(t, find.byKey(const Key('finish-confirm')));
    await tapAndSettle(t, find.byKey(const Key('finished-done')));
    final w = (await t.runAsync(() => db.select(db.workouts).get()))!.single;
    expect(w.endedAt, isNotNull);
  });

  testWidgets('Keep going leaves the workout open', (t) async {
    await pumpScreen(t);
    await log(t);
    await tapAndSettle(t, finishButton);
    await tapAndSettle(t, find.byKey(const Key('keep-going')));
    expect(find.text('Finish workout?'), findsNothing);
    expect(find.text('Set 2 of 3'), findsOneWidget);
    final w = (await t.runAsync(() => db.select(db.workouts).get()))!.single;
    expect(w.endedAt, isNull);
  });

  testWidgets('leaving with nothing logged asks nothing', (t) async {
    await pumpScreen(t);
    await tapAndSettle(t, finishButton);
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

    await t.tap(find.textContaining(RegExp('^Log ')));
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
    await tapAndSettle(t, find.byKey(const Key('workout-tab-plans')));
    await tapAndSettle(t, find.text('Push'));
    expect(find.text(picked[0].name), findsOneWidget);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
  });
}
