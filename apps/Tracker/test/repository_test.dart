import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/db/database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Future<(int planId, Exercise ex)> onePlan() async {
    await db.seedCatalogueIfEmpty();
    final ex = (await db.catalogue()).first;
    final planId = await db.createPlan('My plan', [ex.id]);
    return (planId, ex);
  }

  test('seeding fills the catalogue and creates no plans', () async {
    await db.seedCatalogueIfEmpty();
    expect((await db.catalogue()).length, exerciseCatalogue.length);
    expect(await db.allDayPlans(), isEmpty);
  });

  test('seeding runs only once', () async {
    await db.seedCatalogueIfEmpty();
    await db.seedCatalogueIfEmpty();
    expect((await db.catalogue()).length, exerciseCatalogue.length);
  });

  test('catalogue can be filtered by category', () async {
    await db.seedCatalogueIfEmpty();
    for (final c in ExerciseCategory.values) {
      final list = await db.catalogue(category: c);
      expect(list, isNotEmpty);
      expect(list.every((e) => e.category == c.name), isTrue);
    }
  });

  test('createPlan keeps the order the user picked', () async {
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    final picked = [all[5].id, all[1].id, all[9].id];
    final planId = await db.createPlan('Upper A', picked);

    final plans = await db.allDayPlans();
    expect(plans.map((p) => p.name), ['Upper A']);
    expect((await db.exercisesOfPlan(planId)).map((e) => e.id), picked);
  });

  test('setPlanExercises replaces the exercises of a plan', () async {
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    final planId = await db.createPlan('Day 1', [all[0].id, all[1].id]);

    await db.setPlanExercises(planId, [all[3].id, all[0].id]);

    expect((await db.exercisesOfPlan(planId)).map((e) => e.id), [
      all[3].id,
      all[0].id,
    ]);
  });

  test('logSet numbers the sets of an exercise in a workout 1, 2, 3', () async {
    final (planId, ex) = await onePlan();
    final w = await db.startWorkout(planId, DateTime(2026, 12, 18, 18));

    await db.logSet(w, ex.id, 60, 10, DateTime(2026, 12, 18, 18, 5));
    await db.logSet(w, ex.id, 60, 9, DateTime(2026, 12, 18, 18, 8));

    final sets = await db.setsOf(w, ex.id);
    expect(sets.map((s) => s.setIndex), [1, 2]);
    expect(sets.map((s) => s.reps), [10, 9]);
  });

  test('lastSessionSets returns the latest earlier workout only', () async {
    final (planId, ex) = await onePlan();

    final w1 = await db.startWorkout(planId, DateTime(2026, 12, 11, 18));
    await db.logSet(w1, ex.id, 55, 10, DateTime(2026, 12, 11, 18, 5));
    final w2 = await db.startWorkout(planId, DateTime(2026, 12, 18, 18));
    await db.logSet(w2, ex.id, 60, 8, DateTime(2026, 12, 18, 18, 5));
    await db.logSet(w2, ex.id, 60, 7, DateTime(2026, 12, 18, 18, 9));
    final w3 = await db.startWorkout(planId, DateTime(2026, 12, 19, 18));

    final last = await db.lastSessionSets(ex.id, before: w3);
    expect(last.map((s) => s.weightKg), [60, 60]);
    expect(last.map((s) => s.reps), [8, 7]);
  });

  test('lastSessionSets is empty when the exercise was never logged', () async {
    final (planId, ex) = await onePlan();
    final w = await db.startWorkout(planId, DateTime(2026, 12, 19, 18));
    expect(await db.lastSessionSets(ex.id, before: w), isEmpty);
  });

  test('workoutStartDates lists every workout start', () async {
    final (planId, _) = await onePlan();
    await db.startWorkout(planId, DateTime(2026, 12, 11, 18));
    await db.startWorkout(planId, DateTime(2026, 12, 14, 18));
    expect(await db.workoutStartDates(), [
      DateTime(2026, 12, 11, 18),
      DateTime(2026, 12, 14, 18),
    ]);
  });

  group('history and progress queries', () {
    late List<Exercise> ex;
    late int plan;

    setUp(() async {
      await db.seedCatalogueIfEmpty();
      ex = (await db.catalogue()).take(3).toList();
      plan = await db.createPlan('Push', [ex[0].id, ex[1].id]);
    });

    test(
      'history lists newest first with exercises and ordered sets',
      () async {
        final a = await db.startWorkout(plan, DateTime(2026, 12, 1, 9));
        await db.logSet(a, ex[0].id, 40, 10, DateTime(2026, 12, 1, 9));
        final b = await db.startWorkout(plan, DateTime(2026, 12, 8, 9));
        await db.logSet(b, ex[1].id, 20, 8, DateTime(2026, 12, 8, 9));
        await db.logSet(b, ex[0].id, 42.5, 9, DateTime(2026, 12, 8, 9));
        await db.logSet(b, ex[0].id, 42.5, 8, DateTime(2026, 12, 8, 9));
        await db.finishWorkout(b, DateTime(2026, 12, 8, 10));

        final h = await db.history();
        expect(h.map((w) => w.workout.id), [b, a]);
        expect(h.first.planName, 'Push');
        expect(h.first.workout.endedAt, DateTime(2026, 12, 8, 10));
        // Exercises in the order they were first logged.
        expect(h.first.exercises.map((e) => e.exercise.id), [
          ex[1].id,
          ex[0].id,
        ]);
        expect(h.first.exercises.last.sets.map((s) => s.reps), [9, 8]);
      },
    );

    test('a deleted plan leaves the session with no plan name', () async {
      final w = await db.startWorkout(plan, DateTime(2026, 12, 1, 9));
      await db.logSet(w, ex[0].id, 40, 10, DateTime(2026, 12, 1, 9));
      await db.deletePlan(plan);
      expect((await db.history()).single.planName, isNull);
    });

    test('deleteWorkout removes the session and its sets', () async {
      final w = await db.startWorkout(plan, DateTime(2026, 12, 1, 9));
      await db.logSet(w, ex[0].id, 40, 10, DateTime(2026, 12, 1, 9));
      final other = await db.startWorkout(plan, DateTime(2026, 12, 2, 9));
      await db.logSet(other, ex[0].id, 40, 9, DateTime(2026, 12, 2, 9));
      await db.deleteWorkout(w);
      final h = await db.history();
      expect(h.map((x) => x.workout.id), [other]);
      expect(await db.setsOf(w, ex[0].id), isEmpty);
    });

    test('loggedExercises: only logged ones, latest first', () async {
      final a = await db.startWorkout(plan, DateTime(2026, 12, 1, 9));
      await db.logSet(a, ex[0].id, 40, 10, DateTime(2026, 12, 1, 9));
      final b = await db.startWorkout(plan, DateTime(2026, 12, 8, 9));
      await db.logSet(b, ex[1].id, 20, 8, DateTime(2026, 12, 8, 9));
      expect((await db.loggedExercises()).map((e) => e.id), [
        ex[1].id,
        ex[0].id,
      ]);
    });

    test('sessionsOf: one entry per workout, oldest first', () async {
      final a = await db.startWorkout(plan, DateTime(2026, 12, 1, 9));
      await db.logSet(a, ex[0].id, 40, 10, DateTime(2026, 12, 1, 9));
      await db.logSet(a, ex[0].id, 40, 9, DateTime(2026, 12, 1, 9));
      final b = await db.startWorkout(plan, DateTime(2026, 12, 8, 9));
      await db.logSet(b, ex[0].id, 42.5, 8, DateTime(2026, 12, 8, 9));
      await db.logSet(b, ex[1].id, 20, 8, DateTime(2026, 12, 8, 9));
      final s = await db.sessionsOf(ex[0].id);
      expect(s.map((x) => x.date), [
        DateTime(2026, 12, 1, 9),
        DateTime(2026, 12, 8, 9),
      ]);
      expect(s.first.sets.map((x) => x.reps), [10, 9]);
      expect(s.last.sets.single.weightKg, 42.5);
    });
  });
}
