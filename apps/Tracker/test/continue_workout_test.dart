import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/workout_screen.dart';

void main() {
  late AppDatabase db;
  late List<Exercise> ex;
  late int plan;
  late int workout;

  final now = DateTime(2026, 12, 21, 19);
  final morning = DateTime(2026, 12, 21, 9);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue()).take(3).toList();
    plan = await db.createPlan('Push', [ex[0].id, ex[1].id]);
    // The session ended early: 3 sets of the first exercise, none of the next.
    workout = await db.startWorkout(plan, morning);
    for (var i = 0; i < 3; i++) {
      await db.logSet(workout, ex[0].id, 40, 10, morning);
    }
    await db.finishWorkout(workout, morning.add(const Duration(minutes: 20)));
  });
  tearDown(() => db.close());

  Future<void> wait(WidgetTester t) =>
      t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

  Future<void> settle(WidgetTester t) async {
    await wait(t);
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(1200, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(false),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await settle(t);
  }

  group('database', () {
    test('latestWorkoutOn finds today\'s session with its plan', () async {
      final r = await db.latestWorkoutOn(now);
      expect(r!.workout.id, workout);
      expect(r.planName, 'Push');
      expect(r.sets, 3);
    });

    test('latestWorkoutOn ignores other days and deleted plans', () async {
      expect(await db.latestWorkoutOn(DateTime(2026, 12, 22, 8)), isNull);
      expect(await db.latestWorkoutOn(DateTime(2026, 12, 20, 23)), isNull);
      await db.deletePlan(plan);
      expect(await db.latestWorkoutOn(now), isNull);
    });

    test('latestWorkoutOn takes the newest of the day', () async {
      final later = await db.startWorkout(plan, DateTime(2026, 12, 21, 17));
      await db.logSet(later, ex[1].id, 20, 8, now);
      expect((await db.latestWorkoutOn(now))!.workout.id, later);
    });

    test('setsOfWorkout lists sets in the order logged', () async {
      await db.logSet(workout, ex[1].id, 30, 8, morning);
      final s = await db.setsOfWorkout(workout);
      expect(s.map((e) => e.exerciseId), [
        ex[0].id,
        ex[0].id,
        ex[0].id,
        ex[1].id,
      ]);
    });
  });

  group('workout screen', () {
    testWidgets('continuing opens on the first unfinished exercise', (t) async {
      await pump(t, WorkoutScreen(planId: plan, resumeWorkoutId: workout));
      expect(find.text('Exercise 2 of 2'), findsOneWidget);
      expect(find.text(ex[1].name), findsWidgets);
    });

    testWidgets('the sets already done are shown, the next is set 4', (
      t,
    ) async {
      await db.logSet(workout, ex[1].id, 30, 8, morning); // 1 of 3 done
      await pump(t, WorkoutScreen(planId: plan, resumeWorkoutId: workout));
      expect(find.text('Set 2 of 3'), findsOneWidget);
      // First exercise: swipe back to it, it is complete.
      await t.drag(find.byType(PageView), const Offset(1000, 0));
      await settle(t);
      expect(find.text('All 3 sets logged'), findsOneWidget);
      await t.tap(find.byKey(const Key('add-set')));
      await settle(t);
      expect(find.text('Set 4 of 4'), findsOneWidget);
    });

    testWidgets('new sets go into the same session', (t) async {
      await pump(t, WorkoutScreen(planId: plan, resumeWorkoutId: workout));
      await t.tap(find.textContaining(RegExp('^Log ')));
      await settle(t);
      await t.tap(find.byKey(const Key('finish-button')));
      await settle(t);
      await t.tap(find.byKey(const Key('finish-confirm')));
      await settle(t);
      await t.tap(find.byKey(const Key('finished-done')));
      await settle(t);
      final ws = (await t.runAsync(() => db.select(db.workouts).get()))!;
      expect(ws.length, 1);
      expect(ws.single.startedAt, morning);
      expect(ws.single.endedAt!.isAfter(morning), isTrue);
      final sets = (await t.runAsync(() => db.setsOfWorkout(workout)))!;
      expect(sets.length, 4);
      expect(sets.last.exerciseId, ex[1].id);
      expect(sets.last.setIndex, 1);
    });

    testWidgets('an exercise added in History shows up when continuing', (
      t,
    ) async {
      await db.logSet(workout, ex[2].id, 25, 10, morning);
      await pump(t, WorkoutScreen(planId: plan, resumeWorkoutId: workout));
      expect(find.text('Exercise 2 of 3'), findsOneWidget);
    });

    testWidgets('last time is the session before, not the one continued', (
      t,
    ) async {
      final older = DateTime(2026, 12, 14, 9);
      final w = await db.startWorkout(plan, older);
      await db.logSet(w, ex[1].id, 55, 9, older);
      await pump(t, WorkoutScreen(planId: plan, resumeWorkoutId: workout));
      expect(find.textContaining('55'), findsWidgets);
    });
  });

  group('Today', () {
    Widget today() => Scaffold(body: TodayView(onStart: () {}));

    testWidgets('a finished session is done, not offered to continue', (
      t,
    ) async {
      await pump(t, today());
      expect(find.text('Done today'), findsOneWidget);
      final card = find.byKey(const Key('today-card'));
      for (final words in ['3', 'sets']) {
        expect(
          find.descendant(of: card, matching: find.text(words)),
          findsOneWidget,
        );
      }
      expect(find.byKey(const Key('continue-workout')), findsNothing);
    });

    testWidgets('shows nothing when the session was another day', (t) async {
      await db.deleteWorkout(workout);
      final y = DateTime(2026, 12, 20, 9);
      final w = await db.startWorkout(plan, y);
      await db.logSet(w, ex[0].id, 40, 10, y);
      await pump(t, today());
      expect(find.byKey(const Key('continue-workout')), findsNothing);
      expect(find.byKey(const Key('reopen-workout')), findsNothing);
    });

    testWidgets('one finished by mistake reopens where it stopped', (t) async {
      await pump(t, today());
      await t.tap(find.byKey(const Key('reopen-workout')));
      await settle(t);
      expect(find.text('Exercise 2 of 2'), findsOneWidget);
    });

    testWidgets('Continue opens a cut short workout where it stopped', (
      t,
    ) async {
      await db.customStatement('UPDATE workouts SET ended_at = NULL');
      await pump(t, today());
      expect(find.text('Not finished yet'), findsOneWidget);
      await t.tap(find.byKey(const Key('continue-workout')));
      await settle(t);
      expect(find.text('Exercise 2 of 2'), findsOneWidget);
    });
  });

  group('History', () {
    testWidgets('the menu offers edit and delete, not continue', (t) async {
      await pump(t, const Scaffold(body: HistoryView()));
      await t.tap(find.byTooltip('Options for Push session'));
      await t.pumpAndSettle();
      expect(find.text('Continue this session'), findsNothing);
      expect(find.text('Edit session'), findsOneWidget);
      expect(find.text('Delete session'), findsOneWidget);
    });
  });

  group('edit session', () {
    Future<void> open(WidgetTester t) async {
      await pump(t, const Scaffold(body: HistoryView()));
      await t.tap(find.byTooltip('Options for Push session'));
      await t.pumpAndSettle();
      await t.tap(find.text('Edit session'));
      await settle(t);
    }

    testWidgets('Add set copies the last set and saves it', (t) async {
      await open(t);
      await t.tap(find.byKey(Key('add-set-${ex[0].id}')));
      await settle(t);
      final s = (await t.runAsync(() => db.setsOf(workout, ex[0].id)))!;
      expect(s.length, 4);
      expect(s.last.weightKg, 40);
      expect(s.last.reps, 10);
      expect(s.last.setIndex, 4);
      expect(find.byTooltip('Delete set 4'), findsOneWidget);
    });

    testWidgets('Add exercise picks from the catalogue', (t) async {
      await open(t);
      await t.tap(find.byKey(const Key('add-exercise')));
      await settle(t);
      // The exercise already in the session is not offered.
      expect(find.byKey(Key('add-${ex[0].id}')), findsNothing);
      await t.tap(find.byKey(Key('add-${ex[1].id}')));
      await settle(t);
      expect(find.text(ex[1].name), findsOneWidget);
      final s = (await t.runAsync(() => db.setsOf(workout, ex[1].id)))!;
      expect(s.length, 1);
      expect(s.single.setIndex, 1);
    });

    testWidgets('a set added this way can be continued from the workout', (
      t,
    ) async {
      await open(t);
      await t.tap(find.byKey(const Key('add-exercise')));
      await settle(t);
      await t.tap(find.byKey(Key('add-${ex[2].id}')));
      await settle(t);
      final all = (await t.runAsync(() => db.setsOfWorkout(workout)))!;
      expect(all.length, 4);
      expect(all.last.exerciseId, ex[2].id);
    });
  });
}
