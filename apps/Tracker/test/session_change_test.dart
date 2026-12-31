import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/compare.dart';
import 'package:tracker/logic/session_change.dart';
import 'package:tracker/logic/suggestion.dart';

CompareExercise _ex(int id, List<SetLog> sets, {bool bodyweight = false}) =>
    (id: id, name: 'e$id', bodyweight: bodyweight, sets: sets);

CompareSession _session(int id, DateTime at, List<CompareExercise> exercises) =>
    (id: id, name: 's$id', start: at, finished: true, exercises: exercises);

void main() {
  final older = _session(1, DateTime(2026, 12, 9), [
    _ex(1, const [SetLog(40, 10)]),
  ]);
  final middle = _session(2, DateTime(2026, 12, 16), [
    _ex(2, const [SetLog(20, 10)]),
  ]);
  final newest = _session(3, DateTime(2026, 12, 23), [
    _ex(1, const [SetLog(40, 12)]),
  ]);
  final all = [newest, middle, older];

  group('previousSession', () {
    test('the latest one that started before', () {
      expect(previousSession(newest, all)!.id, 2);
      expect(previousSession(middle, all)!.id, 1);
      expect(previousSession(older, all), isNull);
    });

    test('a session without sets does not count', () {
      final empty = _session(4, DateTime(2026, 12, 20), [_ex(1, const [])]);
      expect(previousSession(newest, [...all, empty])!.id, 2);
    });
  });

  group('exerciseChange', () {
    test('against the last earlier session that had it', () {
      final c = exerciseChange(newest.exercises.first, newest, all);
      expect(c.firstTime, isFalse);
      expect(c.percent, 20);
    });

    test('first time', () {
      final c = exerciseChange(older.exercises.first, older, all);
      expect(c.firstTime, isTrue);
      expect(c.percent, isNull);
    });

    test('bodyweight compares reps', () {
      final a = _session(1, DateTime(2026, 12, 1), [
        _ex(1, const [SetLog(0, 10)], bodyweight: true),
      ]);
      final b = _session(2, DateTime(2026, 12, 2), [
        _ex(1, const [SetLog(0, 9)], bodyweight: true),
      ]);
      expect(exerciseChange(b.exercises.first, b, [b, a]).percent, -10);
    });

    test('nothing to take a share of', () {
      final a = _session(1, DateTime(2026, 12, 1), [
        _ex(1, const [SetLog(0, 10)]),
      ]);
      final b = _session(2, DateTime(2026, 12, 2), [
        _ex(1, const [SetLog(5, 10)]),
      ]);
      final c = exerciseChange(b.exercises.first, b, [b, a]);
      expect(c.firstTime, isFalse);
      expect(c.percent, isNull);
    });
  });

  group('weekByDay', () {
    // Wednesday 16 Dec 2026.
    final now = DateTime(2026, 12, 16, 18);
    ({DateTime start, List<SetLog> sets}) on(int day, int reps) =>
        (start: DateTime(2026, 12, day, 9), sets: [SetLog(10, reps)]);

    test('days trained in either week, Monday first', () {
      final w = weekByDay([on(16, 30), on(14, 10), on(11, 20), on(7, 5)], now);
      expect(w.days.map((d) => d.weekday), [1, 3, 5]);
      expect(w.days.map((d) => d.kg), [100, 300, 0]);
      expect(w.days.map((d) => d.lastKg), [50, 0, 200]);
    });

    test('ahead counts last week only up to today\'s weekday', () {
      final w = weekByDay([on(16, 30), on(11, 20), on(7, 5)], now);
      expect(w.hasLast, isTrue);
      expect(w.ahead, 250);
    });

    test('a session without sets is not a trained day', () {
      final w = weekByDay([
        on(16, 30),
        (start: DateTime(2026, 12, 8, 9), sets: const <SetLog>[]),
      ], now);
      expect(w.days.map((d) => d.weekday), [3]);
      expect(w.hasLast, isFalse);
    });

    test('nothing last week', () {
      final w = weekByDay([on(16, 30)], now);
      expect(w.hasLast, isFalse);
    });
  });
}
