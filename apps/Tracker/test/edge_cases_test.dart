import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/workout_screen.dart';

void main() {
  late AppDatabase db;
  late int planId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    planId = await db.createPlan('Push', [all[0].id, all[1].id]);
  });
  tearDown(() => db.close());

  test('suggestion: mixed weights, only the heaviest counts', () {
    final t = nextTarget(const [
      SetLog(50, 10),
      SetLog(50, 10),
      SetLog(52.5, 10),
    ])!;
    expect(t.weightKg, 52.5);
    expect(t.reps, topReps);
  });

  test('suggestion: 0 kg (bodyweight) still progresses', () {
    final t = nextTarget(const [SetLog(0, 10), SetLog(0, 10), SetLog(0, 10)])!;
    expect(t.weightKg, 2.5);
  });

  test('stats: empty inputs do not crash', () {
    final today = DateTime(2026, 12, 21);
    expect(weeklyTotals(const [], today, 8).length, 8);
    expect(dailyTotals(const [], today).length, 7);
    expect(weekStreak(const [], today), 0);
    expect(bestSet(const []), isNull);
    expect(shareOfSetsAtLeast8(const []), 0);
  });

  test('stats: Sunday belongs to the week that started on Monday', () {
    expect(weekStart(DateTime(2026, 12, 20)), DateTime(2026, 12, 14));
    expect(weekStart(DateTime(2026, 12, 21)), DateTime(2026, 12, 21));
  });

  test('deleting the only set removes the workout', () async {
    final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
    final id = await db.logSet(w, 1, 20, 8, DateTime(2026, 12, 1));
    expect(await db.deleteSet(id), isTrue);
    expect(await db.workoutStartDates(), isEmpty);
  });

  test('deleting a plan keeps its sessions and removes the Continue card',
      () async {
    final w = await db.startWorkout(planId, DateTime(2026, 12, 21, 9));
    await db.logSet(w, 1, 20, 8, DateTime(2026, 12, 21, 9));
    await db.deletePlan(planId);
    expect(await db.latestWorkoutOn(DateTime(2026, 12, 21)), isNull);
    expect((await db.history()).length, 1);
  });

  test('two sets logged at once get different set numbers', () async {
    final w = await db.startWorkout(planId, DateTime(2026, 12, 21));
    await Future.wait([
      db.logSet(w, 1, 20, 8, DateTime(2026, 12, 21)),
      db.logSet(w, 1, 20, 8, DateTime(2026, 12, 21)),
    ]);
    final idx = (await db.setsOf(w, 1)).map((s) => s.setIndex).toList();
    expect(idx.toSet().length, idx.length);
  });

  testWidgets('double tap on the first Log set makes one workout', (t) async {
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
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    final btn = find.textContaining(RegExp('^Log '));
    await t.tap(btn);
    await t.tap(btn, warnIfMissed: false);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect((await db.workoutStartDates()).length, 1);
  });
}
