// Catalogue of push, pull and legs exercises. The user picks from it to build
// their own plans; no plan is preset.
//
// Source: merged from public lists (Wikipedia "List of weight training
// exercises", and push/pull/leg-day guides from Fitbod, Strengthlog, TRX,
// Gymshark, Men's Health, BarBend). No single page lists everything, so
// common equipment variants of the listed movements are included too.

enum ExerciseCategory { push, pull, legs }

class CatalogueExercise {
  const CatalogueExercise(
    this.name,
    this.category,
    this.muscle,
    this.equipment,
  );
  final String name;
  final ExerciseCategory category;
  final String muscle;
  final String equipment;
}

const _push = ExerciseCategory.push;
const _pull = ExerciseCategory.pull;
const _legs = ExerciseCategory.legs;

const exerciseCatalogue = <CatalogueExercise>[
  // Push: chest
  CatalogueExercise('Barbell bench press', _push, 'Chest', 'Barbell'),
  CatalogueExercise('Incline barbell bench press', _push, 'Chest', 'Barbell'),
  CatalogueExercise('Dumbbell bench press', _push, 'Chest', 'Dumbbell'),
  CatalogueExercise('Incline dumbbell press', _push, 'Chest', 'Dumbbell'),
  CatalogueExercise(
    'Smith machine bench press',
    _push,
    'Chest',
    'Smith machine',
  ),
  CatalogueExercise('Chest press machine', _push, 'Chest', 'Machine'),
  CatalogueExercise('Dumbbell fly', _push, 'Chest', 'Dumbbell'),
  CatalogueExercise('Cable fly', _push, 'Chest', 'Cable'),
  CatalogueExercise('Cable crossover', _push, 'Chest', 'Cable'),
  CatalogueExercise('Pec deck fly', _push, 'Chest', 'Machine'),
  CatalogueExercise('Push-ups', _push, 'Chest', 'Bodyweight'),
  CatalogueExercise('Dips', _push, 'Chest', 'Bodyweight'),
  // Push: shoulders
  CatalogueExercise('Barbell overhead press', _push, 'Shoulders', 'Barbell'),
  CatalogueExercise('Dumbbell shoulder press', _push, 'Shoulders', 'Dumbbell'),
  CatalogueExercise(
    'Smith machine shoulder press',
    _push,
    'Shoulders',
    'Smith machine',
  ),
  CatalogueExercise('Shoulder press machine', _push, 'Shoulders', 'Machine'),
  CatalogueExercise('Arnold press', _push, 'Shoulders', 'Dumbbell'),
  CatalogueExercise('Dumbbell lateral raise', _push, 'Shoulders', 'Dumbbell'),
  CatalogueExercise('Cable lateral raise', _push, 'Shoulders', 'Cable'),
  CatalogueExercise('Lateral raise machine', _push, 'Shoulders', 'Machine'),
  CatalogueExercise('Dumbbell front raise', _push, 'Shoulders', 'Dumbbell'),
  CatalogueExercise('Barbell upright row', _push, 'Shoulders', 'Barbell'),
  // Push: triceps
  CatalogueExercise('Cable pushdown', _push, 'Triceps', 'Cable'),
  CatalogueExercise('Rope pushdown', _push, 'Triceps', 'Cable'),
  CatalogueExercise(
    'Overhead cable triceps extension',
    _push,
    'Triceps',
    'Cable',
  ),
  CatalogueExercise(
    'Dumbbell overhead triceps extension',
    _push,
    'Triceps',
    'Dumbbell',
  ),
  CatalogueExercise('Lying triceps extension', _push, 'Triceps', 'Barbell'),
  CatalogueExercise('Dumbbell skullcrusher', _push, 'Triceps', 'Dumbbell'),
  CatalogueExercise('Close-grip bench press', _push, 'Triceps', 'Barbell'),
  CatalogueExercise('Close-grip push-ups', _push, 'Triceps', 'Bodyweight'),

  // Pull: back
  CatalogueExercise('Pull-ups', _pull, 'Back', 'Bodyweight'),
  CatalogueExercise('Chin-ups', _pull, 'Back', 'Bodyweight'),
  CatalogueExercise('Lat pulldown', _pull, 'Back', 'Cable'),
  CatalogueExercise('Barbell bent-over row', _pull, 'Back', 'Barbell'),
  CatalogueExercise('Single-arm dumbbell row', _pull, 'Back', 'Dumbbell'),
  CatalogueExercise('Smith machine row', _pull, 'Back', 'Smith machine'),
  CatalogueExercise('T-bar row', _pull, 'Back', 'Machine'),
  CatalogueExercise('Seated cable row', _pull, 'Back', 'Cable'),
  CatalogueExercise('Seated row machine', _pull, 'Back', 'Machine'),
  CatalogueExercise('Inverted row', _pull, 'Back', 'Bodyweight'),
  CatalogueExercise('Dumbbell pullover', _pull, 'Back', 'Dumbbell'),
  CatalogueExercise('Deadlift', _pull, 'Back', 'Barbell'),
  CatalogueExercise('Back extension', _pull, 'Lower back', 'Bodyweight'),
  // Pull: traps
  CatalogueExercise('Dumbbell shrug', _pull, 'Traps', 'Dumbbell'),
  CatalogueExercise('Barbell shrug', _pull, 'Traps', 'Barbell'),
  // Pull: rear delts
  CatalogueExercise('Face pull', _pull, 'Rear delts', 'Cable'),
  CatalogueExercise(
    'Bent-over rear delt raise',
    _pull,
    'Rear delts',
    'Dumbbell',
  ),
  CatalogueExercise('Rear delt fly machine', _pull, 'Rear delts', 'Machine'),
  // Pull: biceps
  CatalogueExercise('Barbell curl', _pull, 'Biceps', 'Barbell'),
  CatalogueExercise('Alternating dumbbell curl', _pull, 'Biceps', 'Dumbbell'),
  CatalogueExercise('Hammer curl', _pull, 'Biceps', 'Dumbbell'),
  CatalogueExercise('Zottman curl', _pull, 'Biceps', 'Dumbbell'),
  CatalogueExercise('Preacher curl', _pull, 'Biceps', 'EZ bar'),
  CatalogueExercise('Cable curl', _pull, 'Biceps', 'Cable'),
  // Pull: forearms
  CatalogueExercise('Wrist curl', _pull, 'Forearms', 'Dumbbell'),

  // Legs: quads
  CatalogueExercise('Barbell back squat', _legs, 'Quads', 'Barbell'),
  CatalogueExercise('Front squat', _legs, 'Quads', 'Barbell'),
  CatalogueExercise('Goblet squat', _legs, 'Quads', 'Dumbbell'),
  CatalogueExercise('Hack squat', _legs, 'Quads', 'Machine'),
  CatalogueExercise('Leg press', _legs, 'Quads', 'Machine'),
  CatalogueExercise('Leg extension', _legs, 'Quads', 'Machine'),
  CatalogueExercise('Bulgarian split squat', _legs, 'Quads', 'Dumbbell'),
  CatalogueExercise('Barbell lunge', _legs, 'Quads', 'Barbell'),
  CatalogueExercise('Walking lunge', _legs, 'Quads', 'Dumbbell'),
  CatalogueExercise('Wall sit', _legs, 'Quads', 'Bodyweight'),
  // Legs: hamstrings
  CatalogueExercise('Romanian deadlift', _legs, 'Hamstrings', 'Barbell'),
  CatalogueExercise('Stiff-legged deadlift', _legs, 'Hamstrings', 'Barbell'),
  CatalogueExercise(
    'Single-leg Romanian deadlift',
    _legs,
    'Hamstrings',
    'Dumbbell',
  ),
  CatalogueExercise('Lying leg curl', _legs, 'Hamstrings', 'Machine'),
  CatalogueExercise('Seated leg curl', _legs, 'Hamstrings', 'Machine'),
  CatalogueExercise('Good morning', _legs, 'Hamstrings', 'Barbell'),
  CatalogueExercise('Nordic hamstring curl', _legs, 'Hamstrings', 'Bodyweight'),
  CatalogueExercise('Glute-ham raise', _legs, 'Hamstrings', 'GHD bench'),
  // Legs: glutes
  CatalogueExercise('Barbell hip thrust', _legs, 'Glutes', 'Barbell'),
  CatalogueExercise('Glute bridge', _legs, 'Glutes', 'Bodyweight'),
  // Legs: calves
  CatalogueExercise('Standing calf raise', _legs, 'Calves', 'Machine'),
  CatalogueExercise('Seated calf raise', _legs, 'Calves', 'Machine'),
  CatalogueExercise('Single-leg calf raise', _legs, 'Calves', 'Dumbbell'),
  // Legs: adductors
  CatalogueExercise('Hip adduction machine', _legs, 'Adductors', 'Machine'),
];
