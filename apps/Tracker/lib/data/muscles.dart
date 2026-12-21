// Which muscles each catalogue exercise works, split finely enough to show
// the upper and lower chest, the three triceps heads, the two biceps heads,
// the quads and the hamstrings. "Main" muscles do most of the work; "helping"
// muscles assist. This is general lifting knowledge, not medical advice.

enum BodySide { front, back }

enum BodyPart {
  chest('Chest'),
  shoulders('Shoulders'),
  arms('Arms'),
  back('Back'),
  core('Core'),
  legs('Legs');

  const BodyPart(this.label);
  final String label;
}

enum Muscle {
  upperChest('Upper chest', BodyPart.chest, BodySide.front),
  lowerChest('Lower chest', BodyPart.chest, BodySide.front),
  frontDelt('Front delts', BodyPart.shoulders, BodySide.front),
  sideDelt('Side delts', BodyPart.shoulders, BodySide.front),
  rearDelt('Rear delts', BodyPart.shoulders, BodySide.back),
  bicepsLong('Biceps (long head)', BodyPart.arms, BodySide.front),
  bicepsShort('Biceps (short head)', BodyPart.arms, BodySide.front),
  brachialis('Brachialis', BodyPart.arms, BodySide.front),
  forearms('Forearms', BodyPart.arms, BodySide.front),
  tricepsLong('Triceps (long head)', BodyPart.arms, BodySide.back),
  tricepsLateral('Triceps (lateral head)', BodyPart.arms, BodySide.back),
  tricepsMedial('Triceps (medial head)', BodyPart.arms, BodySide.back),
  traps('Traps', BodyPart.back, BodySide.back),
  lats('Lats', BodyPart.back, BodySide.back),
  midBack('Mid back', BodyPart.back, BodySide.back),
  lowerBack('Lower back', BodyPart.back, BodySide.back),
  abs('Abs', BodyPart.core, BodySide.front),
  obliques('Obliques', BodyPart.core, BodySide.front),
  quadsCentre('Quads (centre)', BodyPart.legs, BodySide.front),
  quadsOuter('Quads (outer)', BodyPart.legs, BodySide.front),
  quadsInner('Quads (inner)', BodyPart.legs, BodySide.front),
  adductors('Adductors', BodyPart.legs, BodySide.front),
  glutes('Glutes', BodyPart.legs, BodySide.back),
  hamstringsOuter('Hamstrings (outer)', BodyPart.legs, BodySide.back),
  hamstringsInner('Hamstrings (inner)', BodyPart.legs, BodySide.back),
  calves('Calves', BodyPart.legs, BodySide.back);

  const Muscle(this.label, this.part, this.side);
  final String label;
  final BodyPart part;
  final BodySide side;
}

typedef MuscleInfo = ({List<Muscle> primary, List<Muscle> secondary});

extension MuscleInfoText on MuscleInfo {
  /// The main muscles in plain words, e.g. "Upper chest, lower chest".
  /// All heads of triceps, biceps, quads or hamstrings read as one name.
  String get summary {
    final names = <String>[];
    for (final group in _wholeGroups.entries) {
      if (primary.toSet().containsAll(group.value)) names.add(group.key);
    }
    final covered = {
      for (final g in _wholeGroups.entries)
        if (primary.toSet().containsAll(g.value)) ...g.value,
    };
    for (final m in primary) {
      if (!covered.contains(m)) names.add(m.label);
    }
    return [
      for (var i = 0; i < names.length; i++)
        i == 0 ? names[i] : names[i][0].toLowerCase() + names[i].substring(1),
    ].join(', ');
  }
}

const _wholeGroups = <String, List<Muscle>>{
  'Triceps': [
    Muscle.tricepsLong,
    Muscle.tricepsLateral,
    Muscle.tricepsMedial,
  ],
  'Biceps': [Muscle.bicepsLong, Muscle.bicepsShort],
  'Quads': [Muscle.quadsCentre, Muscle.quadsOuter, Muscle.quadsInner],
  'Hamstrings': [Muscle.hamstringsOuter, Muscle.hamstringsInner],
};

const _chest = [Muscle.upperChest, Muscle.lowerChest];
const _triceps = [
  Muscle.tricepsLong,
  Muscle.tricepsLateral,
  Muscle.tricepsMedial,
];
const _biceps = [Muscle.bicepsLong, Muscle.bicepsShort];
const _quads = [Muscle.quadsCentre, Muscle.quadsOuter, Muscle.quadsInner];
const _hams = [Muscle.hamstringsOuter, Muscle.hamstringsInner];

MuscleInfo _i(List<Muscle> primary, [List<Muscle> secondary = const []]) =>
    (primary: primary, secondary: secondary);

final _flatPress = _i(_chest, [Muscle.frontDelt, ..._triceps]);
final _inclinePress = _i(
  [Muscle.upperChest],
  [Muscle.lowerChest, Muscle.frontDelt, ..._triceps],
);
final _fly = _i(_chest, [Muscle.frontDelt]);
final _overheadPress = _i(
  [Muscle.frontDelt, Muscle.sideDelt],
  [..._triceps, Muscle.upperChest, Muscle.traps],
);
final _lateralRaise = _i([Muscle.sideDelt], [Muscle.traps]);
final _pushdown = _i(
  [Muscle.tricepsLateral, Muscle.tricepsMedial],
  [Muscle.tricepsLong],
);
final _overheadTriceps = _i(
  [Muscle.tricepsLong],
  [Muscle.tricepsLateral, Muscle.tricepsMedial],
);
final _skullcrusher = _i(
  [Muscle.tricepsLong, Muscle.tricepsLateral],
  [Muscle.tricepsMedial],
);
final _closeGrip = _i(_triceps, [Muscle.lowerChest, Muscle.frontDelt]);
final _row = _i(
  [Muscle.lats, Muscle.midBack],
  [Muscle.rearDelt, Muscle.traps, ..._biceps, Muscle.lowerBack],
);
final _pulldown = _i(
  [Muscle.lats],
  [..._biceps, Muscle.midBack, Muscle.rearDelt],
);
final _curl = _i(_biceps, [Muscle.brachialis, Muscle.forearms]);
final _squat = _i(
  [..._quads, Muscle.glutes],
  [..._hams, Muscle.adductors, Muscle.lowerBack, Muscle.abs],
);
final _lunge = _i(
  [..._quads, Muscle.glutes],
  [..._hams, Muscle.adductors, Muscle.calves],
);
final _hinge = _i(
  [..._hams, Muscle.glutes],
  [Muscle.lowerBack, Muscle.forearms],
);
final _legCurl = _i(_hams, [Muscle.calves]);
final _calf = _i([Muscle.calves]);
final _shrug = _i([Muscle.traps], [Muscle.forearms]);

final Map<String, MuscleInfo> _byName = {
  // Push: chest
  'Barbell bench press': _flatPress,
  'Smith machine bench press': _flatPress,
  'Dumbbell bench press': _flatPress,
  'Chest press machine': _flatPress,
  'Incline barbell bench press': _inclinePress,
  'Incline dumbbell press': _inclinePress,
  'Dumbbell fly': _fly,
  'Cable fly': _fly,
  'Cable crossover': _fly,
  'Pec deck fly': _fly,
  'Push-ups': _i(_chest, [Muscle.frontDelt, ..._triceps, Muscle.abs]),
  'Dips': _i(
    [Muscle.lowerChest, ..._triceps],
    [Muscle.frontDelt],
  ),
  // Push: shoulders
  'Barbell overhead press': _overheadPress,
  'Dumbbell shoulder press': _overheadPress,
  'Smith machine shoulder press': _overheadPress,
  'Shoulder press machine': _overheadPress,
  'Arnold press': _overheadPress,
  'Dumbbell lateral raise': _lateralRaise,
  'Cable lateral raise': _lateralRaise,
  'Lateral raise machine': _lateralRaise,
  'Dumbbell front raise': _i([Muscle.frontDelt], [Muscle.upperChest]),
  'Barbell upright row': _i(
    [Muscle.sideDelt, Muscle.traps],
    [Muscle.frontDelt, ..._biceps],
  ),
  // Push: triceps
  'Cable pushdown': _pushdown,
  'Rope pushdown': _pushdown,
  'Overhead cable triceps extension': _overheadTriceps,
  'Dumbbell overhead triceps extension': _overheadTriceps,
  'Lying triceps extension': _skullcrusher,
  'Dumbbell skullcrusher': _skullcrusher,
  'Close-grip bench press': _closeGrip,
  'Close-grip push-ups': _closeGrip,
  // Pull: back
  'Pull-ups': _i(
    [Muscle.lats],
    [..._biceps, Muscle.midBack, Muscle.rearDelt, Muscle.forearms],
  ),
  'Chin-ups': _i(
    [Muscle.lats, Muscle.bicepsShort],
    [Muscle.bicepsLong, Muscle.midBack, Muscle.rearDelt, Muscle.forearms],
  ),
  'Lat pulldown': _pulldown,
  'Barbell bent-over row': _row,
  'Single-arm dumbbell row': _row,
  'Smith machine row': _row,
  'T-bar row': _row,
  'Seated cable row': _row,
  'Seated row machine': _row,
  'Inverted row': _row,
  'Dumbbell pullover': _i(
    [Muscle.lats],
    [Muscle.tricepsLong, Muscle.lowerChest],
  ),
  'Deadlift': _i(
    [Muscle.lowerBack, Muscle.glutes, ..._hams],
    [Muscle.traps, Muscle.lats, ..._quads, Muscle.forearms],
  ),
  'Back extension': _i(
    [Muscle.lowerBack],
    [Muscle.glutes, ..._hams],
  ),
  'Dumbbell shrug': _shrug,
  'Barbell shrug': _shrug,
  'Face pull': _i(
    [Muscle.rearDelt],
    [Muscle.midBack, Muscle.traps, Muscle.sideDelt],
  ),
  'Rear delt fly machine': _i([Muscle.rearDelt], [Muscle.midBack]),
  'Bent-over rear delt raise': _i([Muscle.rearDelt], [Muscle.midBack]),
  // Pull: biceps and forearms
  'Barbell curl': _curl,
  'Alternating dumbbell curl': _curl,
  'Cable curl': _curl,
  'Hammer curl': _i(
    [Muscle.brachialis, Muscle.bicepsLong],
    [Muscle.forearms],
  ),
  'Zottman curl': _i(
    [..._biceps, Muscle.forearms],
    [Muscle.brachialis],
  ),
  'Preacher curl': _i([Muscle.bicepsShort], [Muscle.brachialis]),
  'Wrist curl': _i([Muscle.forearms]),
  // Legs: quads
  'Barbell back squat': _squat,
  'Front squat': _i([..._quads], [Muscle.glutes, Muscle.abs]),
  'Goblet squat': _i([..._quads, Muscle.glutes], [Muscle.abs]),
  'Hack squat': _i(
    [Muscle.quadsOuter, Muscle.quadsInner, Muscle.quadsCentre],
    [Muscle.glutes],
  ),
  'Leg press': _i(
    [..._quads, Muscle.glutes],
    [..._hams, Muscle.adductors],
  ),
  'Leg extension': _i(_quads),
  'Bulgarian split squat': _lunge,
  'Barbell lunge': _lunge,
  'Walking lunge': _lunge,
  'Wall sit': _i(_quads, [Muscle.glutes]),
  // Legs: hamstrings and glutes
  'Romanian deadlift': _hinge,
  'Stiff-legged deadlift': _hinge,
  'Single-leg Romanian deadlift': _hinge,
  'Good morning': _i(
    [..._hams, Muscle.glutes, Muscle.lowerBack],
  ),
  'Lying leg curl': _legCurl,
  'Seated leg curl': _legCurl,
  'Nordic hamstring curl': _i(_hams, [Muscle.glutes, Muscle.calves]),
  'Glute-ham raise': _i(
    [..._hams, Muscle.glutes],
    [Muscle.lowerBack],
  ),
  'Barbell hip thrust': _i([Muscle.glutes], [..._hams]),
  'Glute bridge': _i([Muscle.glutes], [..._hams]),
  'Standing calf raise': _calf,
  'Seated calf raise': _calf,
  'Single-leg calf raise': _calf,
  'Hip adduction machine': _i([Muscle.adductors]),
};

/// The user's own exercises: name to muscles. Filled when the database opens
/// and again whenever an own exercise is added, removed or restored.
final _custom = <String, MuscleInfo>{};

/// Replaces the user's own exercises' muscles.
void setCustomMuscles(Map<String, MuscleInfo> byName) {
  _custom
    ..clear()
    ..addAll(byName);
}

/// The muscles an exercise works. A name that is in neither the table nor the
/// user's own list returns empty lists instead of failing.
MuscleInfo muscleInfo(String exerciseName) =>
    _custom[exerciseName] ?? _byName[exerciseName] ?? _i(const []);

/// Muscles as stored text: "upperChest,lowerChest|frontDelt".
/// Main muscles first, then a bar, then helping muscles.
String encodeMuscles(MuscleInfo info) =>
    '${info.primary.map((m) => m.name).join(',')}'
    '|${info.secondary.map((m) => m.name).join(',')}';

/// The muscles in [text], or empty lists when it is null or unreadable.
/// Unknown names are skipped, so a newer backup cannot break an older app.
MuscleInfo decodeMuscles(String? text) {
  if (text == null) return _i(const []);
  final parts = text.split('|');
  List<Muscle> read(String s) => [
    for (final n in s.split(','))
      for (final m in Muscle.values)
        if (m.name == n) m,
  ];
  return _i(read(parts[0]), parts.length > 1 ? read(parts[1]) : const []);
}
