import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/logic/workout_summary.dart';

void main() {
  ExerciseWork work(
    String name, {
    List<SetLog> last = const [],
    Target? target,
    List<SetLog> done = const [],
  }) => (name: name, last: last, target: target, done: done);

  List<String> names(List<ExerciseWork> list) => [for (final e in list) e.name];

  final pulldown = work(
    'Lat pulldown',
    last: const [SetLog(40, 8)],
    target: const Target(40, 10),
    done: const [SetLog(40, 10)],
  );
  final curl = work(
    'Cable curl',
    last: const [SetLog(25, 9)],
    target: const Target(25, 10),
    done: const [SetLog(25, 9)],
  );
  final fly = work(
    'Pec deck fly',
    last: const [SetLog(35, 10)],
    target: const Target(35, 10),
    done: const [SetLog(35, 10)],
  );
  final press = work('Shoulder press', done: const [SetLog(10, 10)]);
  final row = work(
    'Cable row',
    last: const [SetLog(70, 8)],
    target: const Target(70, 10),
  );

  test('counts what was to beat, what was beaten and what was done', () {
    final s = summariseWorkout([pulldown, curl, fly, press, row]);
    expect(names(s.toBeat), ['Lat pulldown', 'Cable curl', 'Cable row']);
    expect(names(s.beaten), ['Lat pulldown']);
    expect(names(s.exercisesDone), [
      'Lat pulldown',
      'Cable curl',
      'Pec deck fly',
      'Shoulder press',
    ]);
    expect(names(s.baselines), ['Shoulder press']);
  });

  test('a gain has the best set before, after and the change', () {
    final gains = summariseWorkout([pulldown]).gains;
    expect(gains, hasLength(1));
    expect(gains.single.name, 'Lat pulldown');
    expect(gains.single.before.reps, 8);
    expect(gains.single.after.reps, 10);
    expect(gains.single.change, '+2 reps');
  });

  test('a gain without a beat target still counts', () {
    final s = summariseWorkout([
      work(
        'Squat',
        last: const [SetLog(60, 8), SetLog(50, 12)],
        target: const Target(50, 10),
        done: const [SetLog(62.5, 6), SetLog(40, 15)],
      ),
    ]);
    expect(s.toBeat, isEmpty);
    expect(s.gains.single.before.weightKg, 60);
    expect(s.gains.single.after.weightKg, 62.5);
    expect(s.gains.single.change, '+2.5 kg, −2 reps');
  });

  test('same, worse, skipped and new exercises are not gains', () {
    final lighter = work(
      'Deadlift',
      last: const [SetLog(100, 5)],
      done: const [SetLog(90, 12)],
    );
    expect(summariseWorkout([curl, fly, press, row, lighter]).gains, isEmpty);
  });

  test('an empty workout is all empty', () {
    final s = summariseWorkout(const []);
    expect(s.toBeat, isEmpty);
    expect(s.beaten, isEmpty);
    expect(s.exercisesDone, isEmpty);
    expect(s.baselines, isEmpty);
    expect(s.gains, isEmpty);
  });
}
