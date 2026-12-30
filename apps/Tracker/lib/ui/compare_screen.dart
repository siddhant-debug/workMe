import 'package:flutter/material.dart';

import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../logic/volume_change.dart';
import '../theme/tokens.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/round_back_button.dart';
import 'widgets/section_head.dart';

/// A session as the comparison logic takes it.
CompareSession toCompareSession(WorkoutDetail w) => (
  id: w.workout.id,
  name: w.planName ?? 'Workout',
  start: w.workout.startedAt,
  finished: w.workout.endedAt != null,
  exercises: [
    for (final e in w.exercises)
      (
        id: e.exercise.id,
        name: e.exercise.name,
        bodyweight: e.exercise.equipment == 'Bodyweight',
        sets: [for (final s in e.sets) SetLog(s.weightKg, s.reps)],
      ),
  ],
);

double _volumeOf(CompareSession s) =>
    volumeKg([for (final e in s.exercises) ...e.sets]);

/// The heading of the week starting on [week], with the year when it is not
/// this one.
String weekName(DateTime week, DateTime now) {
  final thisWeek = weekStart(now);
  if (week == thisWeek) return 'This week';
  if (week == DateTime(thisWeek.year, thisWeek.month, thisWeek.day - 7)) {
    return 'Last week';
  }
  final year = week.year == now.year ? '' : ' ${week.year}';
  return 'Week of ${week.day} ${months[week.month - 1]}$year';
}

/// What was done in the week called [name] and not in the other one.
String _onlyIn(String name) => name.startsWith('Week of')
    ? 'only in the w${name.substring(1)}'
    : 'only ${name.toLowerCase()}';

/// Two workouts side by side, and any exercise of one against any exercise of
/// the other. Or two weeks: the same, plus the kg of each plan. Nothing here
/// is saved.
class CompareScreen extends StatefulWidget {
  const CompareScreen({
    super.key,
    required WorkoutDetail this.first,
    required WorkoutDetail this.second,
    required this.now,
  }) : sessions = const [],
       firstWeek = null,
       secondWeek = null;

  /// The weeks starting on [firstWeek] and [secondWeek], out of [sessions].
  const CompareScreen.weeks({
    super.key,
    required this.sessions,
    required DateTime this.firstWeek,
    required DateTime this.secondWeek,
    required this.now,
  }) : first = null,
       second = null;

  final WorkoutDetail? first;
  final WorkoutDetail? second;
  final List<WorkoutDetail> sessions;
  final DateTime? firstWeek;
  final DateTime? secondWeek;
  final DateTime now;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  bool get _weeks => widget.firstWeek != null;
  late final List<CompareSession> _all = [
    for (final w in widget.sessions) toCompareSession(w),
  ];
  late final WorkoutComparison _c = _weeks
      ? compareWorkouts(
          weekSession(_all, widget.firstWeek!),
          weekSession(_all, widget.secondWeek!),
        )
      : compareWorkouts(
          toCompareSession(widget.first!),
          toCompareSession(widget.second!),
        );

  /// What each side is called: its date, or its week.
  late final String _olderDate = _weeks
      ? weekName(_c.older.start, widget.now)
      : sessionDate(_c.older, _c.newer, widget.now);
  late final String _newerDate = _weeks
      ? weekName(_c.newer.start, widget.now)
      : sessionDate(_c.newer, _c.older, widget.now);

  Iterable<CompareSession> _inWeek(CompareSession side) =>
      _all.where((s) => weekStart(s.start) == side.start);

  /// The note under a side that still has a workout open. A week is not
  /// unfinished itself, and an open workout without sets is in no figure.
  String? _openNote(CompareSession side) {
    if (!_weeks) return side.finished ? null : 'not finished';
    return _inWeek(side).any((s) => !s.finished && canCompare(s))
        ? 'workout not finished'
        : null;
  }

  /// "Only last week", or "Only on" a date.
  String _onlyTitle(String side) =>
      _weeks ? 'O${_onlyIn(side).substring(1)}' : 'Only on $side';

  CompareExercise? _older;
  CompareExercise? _newer;

  /// The same exercise in [from], to fill in the side that is still empty.
  CompareExercise? _match(CompareExercise e, List<CompareExercise> from) {
    for (final o in from) {
      if (o.id == e.id) return o;
    }
    return null;
  }

  Future<void> _pick({required bool older}) async {
    final picked = await showModalBottomSheet<CompareExercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Tokens.bg,
      builder: (_) => _PickSheet(
        title: 'Exercise from ${older ? _olderDate : _newerDate}',
        options: pickOptions(
          older ? _newer : _older,
          older ? _c.older.exercises : _c.newer.exercises,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (older) {
        _older = picked;
        _newer ??= _match(picked, _c.newer.exercises);
      } else {
        _newer = picked;
        _older ??= _match(picked, _c.older.exercises);
      }
    });
  }

  /// How much of the total change comes from the exercises in both workouts.
  String _splitText() {
    final split = volumeSplit(_c);
    final both = _weeks ? 'both weeks' : 'both workouts';
    if (split.shared == 0) {
      return 'No exercises in $both, so totals only show how much you did.';
    }
    final noun = split.shared == 1 ? 'exercise' : 'exercises';
    final other = split.otherKg;
    return [
      '${split.shared} $noun in $both: ${fmtSigned(split.sharedKg)} kg.',
      if (other != null) 'Other exercises: ${fmtSigned(other)} kg.',
    ].join('\n');
  }

  /// Each plan's kg in both weeks.
  Widget _plans() => Column(
    key: const Key('compare-plans'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHead('By plan'),
      for (final p in planTotals(_all, _c.older.start, _c.newer.start))
        _PlanLine(
          p,
          key: Key('compare-plan-${p.name}'),
          onlyOlder: _onlyIn(_olderDate),
          onlyNewer: _onlyIn(_newerDate),
        ),
    ],
  );

  /// The change in volume, large, over both sessions.
  Widget _hero() {
    final olderKg = _volumeOf(_c.older);
    final newerKg = _volumeOf(_c.newer);
    final change = volumeChange(olderKg, newerKg);
    final bars = volumeBars(olderKg, newerKg);
    final percent = change.percent;
    final kg = '${fmtSigned(change.kg)} kg';
    // With nothing in common the total is no gain and no loss.
    final color = _c.same.isEmpty || change.kg == 0
        ? Tokens.onHero
        : change.kg > 0
        ? Tokens.heroAccent
        : Tokens.onCard(Tokens.down);
    return Column(
      key: const Key('compare-total'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCaption('Total volume', percent == null ? '' : kg),
        Display(
          percent == null ? kg : '${fmtSigned(percent)}%',
          110,
          color: color,
          textKey: const Key('compare-change'),
        ),
        const SizedBox(height: 14),
        _SessionBar(
          key: const Key('compare-older'),
          title: _weeks ? _olderDate : _c.older.name,
          date: _weeks ? null : _olderDate,
          unfinished: _openNote(_c.older),
          kg: olderKg,
          share: bars.older,
        ),
        const SizedBox(height: 14),
        _SessionBar(
          key: const Key('compare-newer'),
          title: _weeks ? _newerDate : _c.newer.name,
          date: _weeks ? null : _newerDate,
          unfinished: _openNote(_c.newer),
          kg: newerKg,
          share: bars.newer,
        ),
        const SizedBox(height: 10),
        if (_weeks)
          _Line.row(
            // Every workout, as the week cards count them.
            countRow(
              'Sessions',
              _inWeek(_c.older).length,
              _inWeek(_c.newer).length,
            ),
            onHero: true,
          ),
        // The volume is in the bars.
        for (final r in _c.totals)
          if (r.label != 'Volume') _Line.row(r, onHero: true),
        const SizedBox(height: 10),
        Text(
          _splitText(),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Tokens.onHero,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final older = _older;
    final newer = _newer;
    return Scaffold(
      body: PanelPage(
        bottomInset: 40,
        top: const Row(
          children: [
            RoundBackButton(key: Key('compare-back')),
            SizedBox(width: 12),
            Expanded(child: Display('Compare', 34)),
          ],
        ),
        hero: _hero(),
        sheet: [
          // Straight on the page, with a line between each two.
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _divided([
              if (_weeks) _plans(),
              for (final (i, e) in _c.same.indexed)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (i == 0) const SectionHead('Same exercises'),
                    _ExerciseBlock(
                      e,
                      key: Key('compare-exercise-${e.newer.id}'),
                      olderDate: _olderDate,
                      newerDate: _newerDate,
                    ),
                  ],
                ),
              if (_c.onlyOlder.isNotEmpty)
                _OnlyBlock(
                  key: const Key('only-older'),
                  title: _onlyTitle(_olderDate),
                  exercises: _c.onlyOlder,
                ),
              if (_c.onlyNewer.isNotEmpty)
                _OnlyBlock(
                  key: const Key('only-newer'),
                  title: _onlyTitle(_newerDate),
                  exercises: _c.onlyNewer,
                ),
              if (!_weeks)
                Column(
                  key: const Key('compare-pick'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHead('Exercise vs exercise'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _PickButton(
                            key: const Key('pick-older'),
                            date: _olderDate,
                            chosen: older,
                            onTap: () => _pick(older: true),
                          ),
                        ),
                        const _Arrow(),
                        Expanded(
                          child: _PickButton(
                            key: const Key('pick-newer'),
                            date: _newerDate,
                            chosen: newer,
                            onTap: () => _pick(older: false),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (older == null || newer == null)
                      const _Note('Pick one exercise from each workout.')
                    else
                      _ExerciseLines(
                        compareExercises(older, newer),
                        olderDate: _olderDate,
                        newerDate: _newerDate,
                      ),
                  ],
                ),
            ]),
          ),
        ],
      ),
    );
  }

  /// [sections] with a line between each two.
  List<Widget> _divided(List<Widget> sections) => [
    for (final (i, section) in sections.indexed) ...[
      if (i > 0)
        Divider(
          height: 40,
          thickness: 2,
          color: Tokens.muted.withValues(alpha: 0.3),
        ),
      section,
    ],
  ];
}

Color _colorOf(Direction d) => switch (d) {
  Direction.up => Tokens.accent,
  Direction.down => Tokens.down,
  Direction.same || Direction.neutral => Tokens.muted,
};

class _Arrow extends StatelessWidget {
  const _Arrow();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text('→', style: TextStyle(color: Tokens.muted, fontSize: 18)),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: Tokens.muted,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    ),
  );
}

/// One side in the hero: name, date, volume and a bar for the volume.
class _SessionBar extends StatelessWidget {
  const _SessionBar({
    super.key,
    required this.title,
    required this.date,
    required this.unfinished,
    required this.kg,
    required this.share,
  });

  final String title;

  /// Null when the title is the date, as with a week.
  final String? date;

  /// Null when nothing is left open.
  final String? unfinished;
  final double kg;

  /// The length of the bar, 1 being the whole width.
  final double share;

  static TextStyle get _small => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: Tokens.onHero,
  );

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A long name or large text moves the volume below.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 12,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Tokens.heroAccent,
                  ),
                ),
                if (date != null) Text(date!, style: _small),
                if (unfinished != null) Text(unfinished!, style: _small),
              ],
            ),
            Text(
              '${fmtAmount(kg)} kg',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Tokens.heroAccent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: share,
            child: Container(
              height: 12,
              decoration: BoxDecoration(
                color: Tokens.heroAccent,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// One exercise of both sessions: its name, how the best set changed, the sets
/// under their dates, and the total.
class _ExerciseBlock extends StatelessWidget {
  const _ExerciseBlock(
    this.comparison, {
    super.key,
    required this.olderDate,
    required this.newerDate,
  });

  final ExerciseComparison comparison;
  final String olderDate;
  final String newerDate;

  CompareRow? _row(String label) =>
      comparison.rows.where((r) => r.label == label).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final best = _row('Best set');
    // Without weights there is no volume, so the reps are the total.
    final total = _row('Volume') ?? _row('Reps');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A long name or large text moves the badge below.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              comparison.newer.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            if (best != null) _Badge(best.change),
          ],
        ),
        const SizedBox(height: 12),
        _SetTable(comparison.sets, olderDate: olderDate, newerDate: newerDate),
        if (total != null) _Line.row(total),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.change);

  final Change change;

  @override
  Widget build(BuildContext context) {
    final colour = _colorOf(change.direction);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        change.text,
        style: TextStyle(color: colour, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// The sets in columns: number, older, newer, change. Large text puts the
/// change under the numbers instead.
class _SetTable extends StatelessWidget {
  const _SetTable(
    this.sets, {
    required this.olderDate,
    required this.newerDate,
  });

  final List<SetPair> sets;
  final String olderDate;
  final String newerDate;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final columns = scaler.scale(10) <= 12;
    final number = scaler.scale(30);
    final small = TextStyle(fontSize: 13, color: Tokens.muted);
    final before = TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w500,
      color: Tokens.muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const after = TextStyle(
      fontSize: 21,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    Widget fit(Widget child, [Alignment at = Alignment.centerLeft]) =>
        FittedBox(fit: BoxFit.scaleDown, alignment: at, child: child);
    Widget changeOf(SetPair p) => Text(
      p.change.text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: _colorOf(p.change.direction),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SizedBox(width: number, child: Text('Set', style: small)),
            Expanded(child: Text(olderDate, style: small)),
            const SizedBox(width: 8),
            Expanded(child: Text(newerDate, style: small)),
            if (columns) ...[
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Change',
                  style: small,
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        for (final p in sets)
          MergeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Tokens.muted.withValues(alpha: 0.2),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: number,
                        child: Text(
                          '${p.number}',
                          semanticsLabel: 'Set ${p.number}',
                          style: small,
                        ),
                      ),
                      Expanded(
                        child: fit(Text(p.before ?? noChange, style: before)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: fit(Text(p.after ?? noChange, style: after)),
                      ),
                      if (columns) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: fit(changeOf(p), Alignment.centerRight),
                        ),
                      ],
                    ],
                  ),
                  if (!columns) changeOf(p),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// An exercise name over its lines.
class _Block extends StatelessWidget {
  const _Block({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        ...children,
      ],
    ),
  );
}

/// "Reps   24 → 38   +14". Every part wraps, so nothing is cut off.
class _Line extends StatelessWidget {
  _Line.row(CompareRow r, {this.onHero = false})
    : label = r.label,
      before = r.before,
      after = r.after,
      change = r.change;

  final String label;
  final String before;
  final String after;
  final Change change;

  /// On the hero card, which has its own two colours.
  final bool onHero;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: TextStyle(
                color: onHero ? Tokens.heroAccent : Tokens.muted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              '$before → $after',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              change.text,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: onHero ? Tokens.onHero : _colorOf(change.direction),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Any two picked exercises: the totals, then the sets.
class _ExerciseLines extends StatelessWidget {
  const _ExerciseLines(
    this.comparison, {
    required this.olderDate,
    required this.newerDate,
  });

  final ExerciseComparison comparison;
  final String olderDate;
  final String newerDate;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!comparison.sameExercise)
        const _Note("Different exercises: weights aren't directly comparable."),
      for (final r in comparison.rows) _Line.row(r),
      const SizedBox(height: 10),
      _SetTable(comparison.sets, olderDate: olderDate, newerDate: newerDate),
    ],
  );
}

/// A plan's kg in two weeks: "100 kg → 150 kg   +50 kg", or which week it
/// was done in.
class _PlanLine extends StatelessWidget {
  const _PlanLine(
    this.plan, {
    super.key,
    required this.onlyOlder,
    required this.onlyNewer,
  });

  final PlanTotal plan;

  /// Shown when the plan was done in that week alone.
  final String onlyOlder;
  final String onlyNewer;

  @override
  Widget build(BuildContext context) {
    final older = plan.olderKg;
    final newer = plan.newerKg;
    String kg(double? v) => v == null ? noChange : '${fmtAmount(v)} kg';
    final diff = older == null || newer == null ? null : roundKg(newer - older);
    final colour = diff == null || diff == 0
        ? Tokens.muted
        : diff > 0
        ? Tokens.accent
        : Tokens.down;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              plan.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            // Large text moves the change below.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  '${kg(older)} → ${kg(newer)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  diff != null
                      ? fmtChange(kg: diff)
                      : newer == null
                      ? onlyOlder
                      : onlyNewer,
                  style: TextStyle(color: colour, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OnlyBlock extends StatelessWidget {
  const _OnlyBlock({super.key, required this.title, required this.exercises});

  final String title;
  final List<CompareExercise> exercises;

  @override
  Widget build(BuildContext context) => _Block(
    title: title,
    children: [
      for (final e in exercises)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(e.name)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  fmtSets(e.sets, bodyweight: e.bodyweight),
                  textAlign: TextAlign.right,
                  style: TextStyle(color: Tokens.soft),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class _PickButton extends StatelessWidget {
  const _PickButton({
    super.key,
    required this.date,
    required this.chosen,
    required this.onTap,
  });

  final String date;
  final CompareExercise? chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = chosen?.name;
    return Semantics(
      button: true,
      label: 'Exercise from $date: ${name ?? 'none chosen'}',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Tokens.control,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: chosen == null ? Tokens.line : Tokens.accent,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Note(date),
              const SizedBox(height: 2),
              Text(
                name ?? 'Choose',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: chosen == null ? Tokens.accent : Tokens.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickSheet extends StatelessWidget {
  const _PickSheet({required this.title, required this.options});

  final String title;
  final List<PickOption> options;

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(
      Tokens.side,
      20,
      Tokens.side,
      40,
    ),
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      ),
      for (final (i, o) in options.indexed) ...[
        if (o.group != null && (i == 0 || options[i - 1].group != o.group))
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _Note(switch (o.group!) {
              PickGroup.same => 'Same',
              PickGroup.similar => 'Similar',
              PickGroup.other => 'Others',
            }),
          ),
        ListTile(
          key: Key('pick-item-${o.exercise.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(o.exercise.name),
          subtitle: Text(
            fmtSets(o.exercise.sets, bodyweight: o.exercise.bodyweight),
            style: TextStyle(color: Tokens.muted),
          ),
          onTap: () => Navigator.of(context).pop(o.exercise),
        ),
      ],
    ],
  );
}
