import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';

void main() {
  test('names are unique, ignoring case', () {
    final names = exerciseCatalogue.map((e) => e.name.toLowerCase()).toList();
    expect(names.toSet().length, names.length);
  });

  test('every entry has a name, a muscle and an equipment', () {
    for (final e in exerciseCatalogue) {
      expect(e.name.trim(), isNotEmpty);
      expect(e.muscle.trim(), isNotEmpty, reason: e.name);
      expect(e.equipment.trim(), isNotEmpty, reason: e.name);
    }
  });

  test('push, pull and legs each have at least 20 exercises', () {
    for (final c in ExerciseCategory.values) {
      final n = exerciseCatalogue.where((e) => e.category == c).length;
      expect(n, greaterThanOrEqualTo(20), reason: c.name);
    }
  });

  test('every muscle belongs to one category only', () {
    final byMuscle = <String, Set<ExerciseCategory>>{};
    for (final e in exerciseCatalogue) {
      byMuscle.putIfAbsent(e.muscle, () => {}).add(e.category);
    }
    for (final entry in byMuscle.entries) {
      expect(entry.value.length, 1, reason: entry.key);
    }
  });
}
