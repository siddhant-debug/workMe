import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/data/similar_exercises.dart';

void main() {
  tearDown(() => setCustomMuscles({}));

  test('every catalogue exercise is in exactly one group', () {
    final grouped = [for (final g in similarGroups.values) ...g];
    expect(grouped.toSet().length, grouped.length, reason: 'listed twice');
    expect(grouped.toSet(), {for (final e in exerciseCatalogue) e.name});
  });

  test('the pairs asked for are similar, both ways round', () {
    const pairs = [
      ('Barbell bent-over row', 'Seated cable row'),
      ('Barbell bent-over row', 'Smith machine row'),
      ('Incline dumbbell press', 'Barbell bench press'),
      ('Incline dumbbell press', 'Dumbbell bench press'),
      ('Dumbbell bench press', 'Chest press machine'),
      ('Dumbbell shoulder press', 'Shoulder press machine'),
      ('Rope pushdown', 'Overhead cable triceps extension'),
      ('Hammer curl', 'Preacher curl'),
    ];
    for (final (a, b) in pairs) {
      expect(areSimilar(a, b), isTrue, reason: '$a / $b');
      expect(areSimilar(b, a), isTrue, reason: '$b / $a');
    }
  });

  test('exercises of different groups are not similar', () {
    expect(areSimilar('Deadlift', 'Barbell back squat'), isFalse);
    expect(areSimilar('Barbell bench press', 'Barbell curl'), isFalse);
    expect(areSimilar('Barbell bench press', 'Cable crossover'), isFalse);
  });

  test('an own exercise is similar when it shares a main muscle', () {
    setCustomMuscles({
      'Incline dumbbell curls': (
        primary: [Muscle.bicepsLong],
        secondary: [Muscle.forearms],
      ),
      'Spider curl': (primary: [Muscle.bicepsLong], secondary: []),
    });
    expect(areSimilar('Incline dumbbell curls', 'Hammer curl'), isTrue);
    expect(areSimilar('Hammer curl', 'Incline dumbbell curls'), isTrue);
    expect(areSimilar('Incline dumbbell curls', 'Spider curl'), isTrue);
    // Only a helping muscle in common.
    expect(areSimilar('Incline dumbbell curls', 'Wrist curl'), isFalse);
  });

  test('an own exercise with no muscles set is similar to nothing', () {
    expect(areSimilar('Mystery move', 'Barbell curl'), isFalse);
    expect(areSimilar('Mystery move', 'Other mystery'), isFalse);
  });
}
