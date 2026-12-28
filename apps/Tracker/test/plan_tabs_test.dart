import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/plan_tabs.dart';

void main() {
  const plans = [(id: 1, name: 'Chest'), (id: 2, name: 'Back'), (id: 3, name: 'Arms')];

  test('a plan has a tab once a set was logged in it', () {
    final tabs = planTabs(
      plans: plans,
      splitDays: const [],
      planExercises: const {},
      sessions: const [
        (planId: 2, exerciseIds: [20]),
        (planId: 3, exerciseIds: []),
        (planId: null, exerciseIds: [10]),
      ],
    );
    expect([for (final t in tabs) t.name], ['Back']);
  });

  test('tabs follow the split, then the other plans', () {
    final tabs = planTabs(
      plans: plans,
      splitDays: const [3, null, 2, 3],
      planExercises: const {},
      sessions: const [
        (planId: 1, exerciseIds: [1]),
        (planId: 2, exerciseIds: [2]),
        (planId: 3, exerciseIds: [3]),
      ],
    );
    expect([for (final t in tabs) t.name], ['Arms', 'Back', 'Chest']);
  });

  test('exercises are those logged in the plan, in its order', () {
    final tabs = planTabs(
      plans: plans,
      splitDays: const [],
      planExercises: const {
        1: [11, 12, 13],
      },
      // 99 was swapped in for one session; 13 was never done.
      sessions: const [
        (planId: 1, exerciseIds: [99, 12]),
        (planId: 1, exerciseIds: [11]),
      ],
    );
    expect(tabs.single.exerciseIds, [11, 12, 99]);
  });

  test('muscles fall into body parts', () {
    expect(muscleGroup('Chest'), 'Chest');
    expect(muscleGroup('Lower back'), 'Back');
    expect(muscleGroup('Traps'), 'Back');
    expect(muscleGroup('Rear delts'), 'Shoulders');
    expect(muscleGroup('Triceps'), 'Arms');
    expect(muscleGroup('Abs'), 'Core');
    expect(muscleGroup('Adductors'), 'Legs');
    // An own exercise stores the body part itself.
    expect(muscleGroup('Arms'), 'Arms');
    expect(muscleGroup('Something'), 'Other');
    expect(muscleGroups.last, 'Other');
  });
}
