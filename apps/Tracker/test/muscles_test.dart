import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';

void main() {
  test('every catalogue exercise has at least one main muscle', () {
    for (final e in exerciseCatalogue) {
      final info = muscleInfo(e.name);
      expect(info.primary, isNotEmpty, reason: e.name);
    }
  });

  test('no muscle is both main and helping in the same exercise', () {
    for (final e in exerciseCatalogue) {
      final info = muscleInfo(e.name);
      expect(
        info.primary.toSet().intersection(info.secondary.toSet()),
        isEmpty,
        reason: e.name,
      );
    }
  });

  test('every muscle has a label and a body part', () {
    for (final m in Muscle.values) {
      expect(m.label, isNotEmpty);
      expect(m.part.label, isNotEmpty);
    }
  });

  test('the chest is split into upper and lower', () {
    expect(muscleInfo('Incline barbell bench press').primary, [
      Muscle.upperChest,
    ]);
    expect(
      muscleInfo('Barbell bench press').primary,
      containsAll([Muscle.upperChest, Muscle.lowerChest]),
    );
    expect(muscleInfo('Dips').primary, contains(Muscle.lowerChest));
  });

  test('triceps heads: pushdown, overhead and skullcrusher differ', () {
    expect(
      muscleInfo('Rope pushdown').primary,
      containsAll([Muscle.tricepsLateral, Muscle.tricepsMedial]),
    );
    expect(muscleInfo('Rope pushdown').secondary, [Muscle.tricepsLong]);
    expect(
      muscleInfo('Overhead cable triceps extension').primary,
      contains(Muscle.tricepsLong),
    );
    expect(
      muscleInfo('Dumbbell skullcrusher').primary,
      contains(Muscle.tricepsLong),
    );
  });

  test('biceps heads: preacher is short head, hammer is brachialis', () {
    expect(muscleInfo('Preacher curl').primary, [Muscle.bicepsShort]);
    expect(muscleInfo('Hammer curl').primary, contains(Muscle.brachialis));
    expect(
      muscleInfo('Barbell curl').primary,
      containsAll([Muscle.bicepsLong, Muscle.bicepsShort]),
    );
  });

  test('legs: quads have three parts, hamstrings two', () {
    expect(
      muscleInfo('Leg extension').primary,
      containsAll([
        Muscle.quadsCentre,
        Muscle.quadsOuter,
        Muscle.quadsInner,
      ]),
    );
    expect(
      muscleInfo('Lying leg curl').primary,
      containsAll([Muscle.hamstringsOuter, Muscle.hamstringsInner]),
    );
  });

  test('an unknown exercise gets no muscles instead of crashing', () {
    final info = muscleInfo('Something I made up');
    expect(info.primary, isEmpty);
    expect(info.secondary, isEmpty);
    expect(info.summary, '');
  });

  test('summary lists the main muscles in plain words', () {
    expect(muscleInfo('Preacher curl').summary, 'Biceps (short head)');
    expect(
      muscleInfo('Barbell bench press').summary,
      'Upper chest, lower chest',
    );
  });

  test('each muscle is drawn on the front or the back', () {
    final front = Muscle.values.where((m) => m.side == BodySide.front);
    final back = Muscle.values.where((m) => m.side == BodySide.back);
    expect(front, isNotEmpty);
    expect(back, isNotEmpty);
    expect(front.length + back.length, Muscle.values.length);
  });
}
