import 'muscles.dart';

/// Catalogue exercises that do much the same job, for suggestions when two
/// exercises are compared. Every catalogue exercise is in exactly one group.
const similarGroups = <String, List<String>>{
  'Chest press': [
    'Barbell bench press',
    'Incline barbell bench press',
    'Dumbbell bench press',
    'Incline dumbbell press',
    'Smith machine bench press',
    'Chest press machine',
    'Push-ups',
    'Dips',
  ],
  'Chest fly': ['Dumbbell fly', 'Cable fly', 'Cable crossover', 'Pec deck fly'],
  'Shoulder press': [
    'Barbell overhead press',
    'Dumbbell shoulder press',
    'Smith machine shoulder press',
    'Shoulder press machine',
    'Arnold press',
  ],
  'Side delts': [
    'Dumbbell lateral raise',
    'Cable lateral raise',
    'Lateral raise machine',
    'Barbell upright row',
  ],
  'Front delts': ['Dumbbell front raise'],
  'Triceps': [
    'Cable pushdown',
    'Rope pushdown',
    'Overhead cable triceps extension',
    'Dumbbell overhead triceps extension',
    'Lying triceps extension',
    'Dumbbell skullcrusher',
    'Close-grip bench press',
    'Close-grip push-ups',
  ],
  'Vertical pull': [
    'Pull-ups',
    'Chin-ups',
    'Lat pulldown',
    'Dumbbell pullover',
  ],
  'Row': [
    'Barbell bent-over row',
    'Single-arm dumbbell row',
    'Smith machine row',
    'T-bar row',
    'Seated cable row',
    'Seated row machine',
    'Inverted row',
  ],
  'Hip hinge': [
    'Deadlift',
    'Romanian deadlift',
    'Stiff-legged deadlift',
    'Single-leg Romanian deadlift',
    'Good morning',
    'Back extension',
  ],
  'Shrug': ['Dumbbell shrug', 'Barbell shrug'],
  'Rear delts': [
    'Face pull',
    'Bent-over rear delt raise',
    'Rear delt fly machine',
  ],
  'Biceps': [
    'Barbell curl',
    'Alternating dumbbell curl',
    'Hammer curl',
    'Zottman curl',
    'Preacher curl',
    'Cable curl',
  ],
  'Forearms': ['Wrist curl'],
  'Squat / leg press': [
    'Barbell back squat',
    'Front squat',
    'Goblet squat',
    'Hack squat',
    'Leg press',
    'Wall sit',
  ],
  'Lunge': ['Bulgarian split squat', 'Barbell lunge', 'Walking lunge'],
  'Quad extension': ['Leg extension'],
  'Leg curl': [
    'Lying leg curl',
    'Seated leg curl',
    'Nordic hamstring curl',
    'Glute-ham raise',
  ],
  'Glutes': ['Barbell hip thrust', 'Glute bridge'],
  'Calves': [
    'Standing calf raise',
    'Seated calf raise',
    'Single-leg calf raise',
  ],
  'Adductors': ['Hip adduction machine'],
};

final Map<String, String> _groupOf = {
  for (final g in similarGroups.entries)
    for (final name in g.value) name: g.key,
};

/// Whether two exercises do much the same job. The user's own exercises are
/// in no group, so they match on a shared main muscle instead.
bool areSimilar(String a, String b) {
  final groupA = _groupOf[a];
  final groupB = _groupOf[b];
  if (groupA != null && groupB != null) return groupA == groupB;
  return muscleInfo(a).primary.any(muscleInfo(b).primary.contains);
}
