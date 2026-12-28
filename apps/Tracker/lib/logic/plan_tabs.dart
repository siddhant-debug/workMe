/// The tabs of Progress and History: the user's own plans, and the body parts
/// the All list is grouped by.
library;

/// A plan as a tab. [exerciseIds] are those done in its sessions, in the
/// plan's order, then any no longer in it.
typedef PlanTab = ({int planId, String name, List<int> exerciseIds});

/// The plans with at least one logged set: those of the split first, in its
/// order, then the rest.
List<PlanTab> planTabs({
  required List<({int id, String name})> plans,
  required List<int?> splitDays,
  required Map<int, List<int>> planExercises,
  required List<({int? planId, List<int> exerciseIds})> sessions,
}) {
  final done = <int, Set<int>>{};
  for (final s in sessions) {
    final plan = s.planId;
    if (plan == null || s.exerciseIds.isEmpty) continue;
    (done[plan] ??= {}).addAll(s.exerciseIds);
  }
  final names = {for (final p in plans) p.id: p.name};
  final order = <int>{
    for (final d in splitDays) ?d,
    for (final p in plans) p.id,
  };
  return [
    for (final id in order)
      if (done.containsKey(id) && names.containsKey(id))
        (
          planId: id,
          name: names[id]!,
          exerciseIds: <int>{
            for (final e in planExercises[id] ?? const <int>[])
              if (done[id]!.contains(e)) e,
            ...done[id]!,
          }.toList(),
        ),
  ];
}

const muscleGroups = [
  'Chest',
  'Back',
  'Shoulders',
  'Arms',
  'Core',
  'Legs',
  'Other',
];

const _groupOf = {
  'Lower back': 'Back',
  'Traps': 'Back',
  'Rear delts': 'Shoulders',
  'Biceps': 'Arms',
  'Triceps': 'Arms',
  'Forearms': 'Arms',
  'Abs': 'Core',
  'Quads': 'Legs',
  'Hamstrings': 'Legs',
  'Glutes': 'Legs',
  'Calves': 'Legs',
  'Adductors': 'Legs',
};

/// The body part of an exercise's muscle.
String muscleGroup(String muscle) {
  final group = _groupOf[muscle] ?? muscle;
  return muscleGroups.contains(group) ? group : 'Other';
}

/// [all] under its body parts, in the order of [muscleGroups]. A part with
/// nothing in it is left out.
List<({String part, List<T> items})> byBodyPart<T>(
  Iterable<T> all,
  String Function(T) muscle,
) {
  final found = <String, List<T>>{};
  for (final e in all) {
    (found[muscleGroup(muscle(e))] ??= []).add(e);
  }
  return [
    for (final part in muscleGroups)
      if (found[part] case final items?) (part: part, items: items),
  ];
}
