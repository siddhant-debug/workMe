/// The plans setup offers. Exercise names are those of the catalogue.
library;

class ReadyPlan {
  const ReadyPlan({
    required this.id,
    required this.name,
    required this.caption,
    required this.days,
    this.split = false,
  });

  final String id;
  final String name;
  final String caption;

  /// The plans it makes, in order: name and exercises.
  final Map<String, List<String>> days;

  /// The days are also made into a split with [name].
  final bool split;
}

const readyPlans = [
  ReadyPlan(
    id: 'ppl',
    name: 'Push, Pull, Legs',
    caption: 'Three days, then repeat',
    split: true,
    days: {
      'Push Day': [
        'Barbell bench press',
        'Incline dumbbell press',
        'Dumbbell shoulder press',
        'Dumbbell lateral raise',
        'Rope pushdown',
      ],
      'Pull Day': [
        'Lat pulldown',
        'Seated cable row',
        'Face pull',
        'Barbell curl',
        'Hammer curl',
      ],
      'Leg Day': [
        'Barbell back squat',
        'Romanian deadlift',
        'Leg press',
        'Lying leg curl',
        'Standing calf raise',
      ],
    },
  ),
  ReadyPlan(
    id: 'ul',
    name: 'Upper, Lower',
    caption: 'Two days, then repeat',
    split: true,
    days: {
      'Upper': [
        'Barbell bench press',
        'Lat pulldown',
        'Dumbbell shoulder press',
        'Seated cable row',
        'Barbell curl',
        'Rope pushdown',
      ],
      'Lower': [
        'Barbell back squat',
        'Romanian deadlift',
        'Leg press',
        'Leg extension',
        'Standing calf raise',
      ],
    },
  ),
  ReadyPlan(
    id: 'fb',
    name: 'Full body',
    caption: 'One day, every time',
    days: {
      'Full body': [
        'Barbell back squat',
        'Barbell bench press',
        'Lat pulldown',
        'Dumbbell shoulder press',
        'Romanian deadlift',
        'Barbell curl',
      ],
    },
  ),
];
