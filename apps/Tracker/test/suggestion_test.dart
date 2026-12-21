import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/suggestion.dart';

void main() {
  test('no history gives no target', () {
    expect(nextTarget([]), isNull);
  });

  test('3 sets of 10 adds 2.5 kg and restarts at 8 reps', () {
    final t = nextTarget(const [
      SetLog(60, 10),
      SetLog(60, 10),
      SetLog(60, 10),
    ]);
    expect(t!.weightKg, 62.5);
    expect(t.reps, 8);
  });

  test('a set under 10 keeps the weight and aims for 10', () {
    final t = nextTarget(const [SetLog(60, 10), SetLog(60, 10), SetLog(60, 9)]);
    expect(t!.weightKg, 60);
    expect(t.reps, 10);
  });

  test('fewer than 3 sets keeps the weight', () {
    final t = nextTarget(const [SetLog(60, 10), SetLog(60, 10)]);
    expect(t!.weightKg, 60);
    expect(t.reps, 10);
  });

  test('uses the heaviest weight of the session', () {
    final t = nextTarget(const [
      SetLog(60, 10),
      SetLog(62.5, 10),
      SetLog(62.5, 10),
      SetLog(62.5, 10),
    ]);
    expect(t!.weightKg, 65);
    expect(t.reps, 8);
  });

  test('sets at a lighter weight do not count towards the 3 sets', () {
    final t = nextTarget(const [
      SetLog(60, 10),
      SetLog(60, 10),
      SetLog(62.5, 10),
    ]);
    expect(t!.weightKg, 62.5);
    expect(t.reps, 10);
  });
}
