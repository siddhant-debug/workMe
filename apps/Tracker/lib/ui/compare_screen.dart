import 'package:flutter/material.dart';

import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/compare_view.dart';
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
import 'widgets/sheen.dart';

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

/// The week called [name] as it reads inside a sentence.
String _inSentence(String name) => name.startsWith('Week of')
    ? 'in the w${name.substring(1)}'
    : name.toLowerCase();

/// Two workouts side by side, or two weeks. A switch at the top goes from one
/// kind to the other: what was picked, or this week against last week, or the
/// latest workout against the one before it on its plan. Nothing is saved.
class CompareScreen extends StatefulWidget {
  const CompareScreen({
    super.key,
    required WorkoutDetail this.first,
    required WorkoutDetail this.second,
    required this.now,
    this.sessions = const [],
  }) : firstWeek = null,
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

  /// Every session, which the weeks and the other side of the switch are
  /// taken from.
  final List<WorkoutDetail> sessions;
  final DateTime? firstWeek;
  final DateTime? secondWeek;
  final DateTime now;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  late bool _weeks = widget.firstWeek != null;

  late final List<CompareSession> _all = [
    for (final w in widget.sessions) toCompareSession(w),
  ];

  /// Null when there are no two weeks to show.
  late final ({DateTime older, DateTime newer})? _weekPair =
      widget.firstWeek != null
      ? (older: widget.firstWeek!, newer: widget.secondWeek!)
      : defaultWeeks(_all, widget.now);

  /// Null when there are no two workouts to show.
  late final ({CompareSession older, CompareSession newer})? _sessionPair =
      widget.first != null
      ? (
          older: toCompareSession(widget.first!),
          newer: toCompareSession(widget.second!),
        )
      : latestPair([
          for (final w in widget.sessions)
            (planId: w.workout.planId, session: toCompareSession(w)),
        ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 40),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(Tokens.side, 0, Tokens.side, 18),
            child: Row(
              children: [
                RoundBackButton(key: Key('compare-back')),
                SizedBox(width: 14),
                Expanded(child: Display('Compare', 32)),
              ],
            ),
          ),
          if (_weekPair != null && _sessionPair != null) _switch(),
          ...(_weeks ? _weekContent() : _workoutContent()),
        ],
      ),
    ),
  );

  Widget _switch() {
    Widget side(String text, Key key, {required bool weeks}) {
      final selected = _weeks == weeks;
      final color = selected ? Tokens.text : Tokens.control;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            key: key,
            onPressed: () => setState(() => _weeks = weeks),
            style: Sheen.onButton(
              TextButton.styleFrom(
                backgroundColor: color,
                foregroundColor: selected ? Tokens.bg : Tokens.text,
                minimumSize: const Size.fromHeight(44),
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              color,
              Tokens.pill,
            ),
            child: Text(text),
          ),
        ),
      );
    }

    return Padding(
      key: const Key('compare-switch'),
      padding: const EdgeInsets.fromLTRB(Tokens.side, 0, Tokens.side, 16),
      child: Row(
        children: [
          side('Weeks', const Key('compare-weeks'), weeks: true),
          const SizedBox(width: 8),
          side('Workouts', const Key('compare-workouts'), weeks: false),
        ],
      ),
    );
  }

  /// The change in volume, large, over a bar for each side.
  Widget _card({
    required String heading,
    required double olderKg,
    required double newerKg,
    required _SessionBar Function(Key, double kg, double share, Color) older,
    required _SessionBar Function(Key, double kg, double share, Color) newer,
    required List<String> lines,
    required bool neutral,
  }) {
    final change = volumeChange(olderKg, newerKg);
    final bars = volumeBars(olderKg, newerKg);
    final percent = change.percent;
    final kg = '${fmtSigned(change.kg)} kg';
    // The colour goes with the figure shown: the percent where there is one.
    final shown = percent ?? change.kg;
    return Sheen(
      color: Tokens.hero,
      radius: Tokens.panelRadius,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.side, 22, Tokens.side, 22),
        child: OnHero(
          child: Builder(
            builder: (_) => Column(
              key: const Key('compare-total'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HeroCaption(heading, percent == null ? '' : kg),
                Display(
                  percent == null ? kg : '${fmtSigned(percent)}%',
                  84,
                  // With nothing in common the total is no gain and no loss.
                  color: neutral || shown == 0
                      ? Tokens.onHero
                      : shown > 0
                      ? Tokens.heroAccent
                      : Tokens.onCard(Tokens.down),
                  textKey: const Key('compare-change'),
                ),
                const SizedBox(height: 10),
                older(
                  const Key('compare-older'),
                  olderKg,
                  bars.older,
                  Color.lerp(Tokens.hero, Tokens.onHero, 0.35)!,
                ),
                const SizedBox(height: 12),
                newer(
                  const Key('compare-newer'),
                  newerKg,
                  bars.newer,
                  Tokens.heroAccent,
                ),
                for (final (i, line) in lines.indexed) ...[
                  SizedBox(height: i == 0 ? 14 : 6),
                  Text(
                    line,
                    key: i == 0 ? const Key('compare-line') : null,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Tokens.onHero,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _workoutContent() {
    final pair = _sessionPair!;
    final c = compareWorkouts(pair.older, pair.newer);
    final now = widget.now;
    final olderDate = sessionDate(c.older, c.newer, now);
    final newerDate = sessionDate(c.newer, c.older, now);
    // A deleted plan leaves no id, so two of them are not known to be one.
    final plans = {
      for (final w in [...widget.sessions, ?widget.first, ?widget.second])
        w.workout.id: w.workout.planId,
    };
    final plan = plans[c.newer.id];
    final samePlan = plan != null && plans[c.older.id] == plan;
    _SessionBar Function(Key, double, double, Color) bar(
      CompareSession s,
      String date,
    ) =>
        (key, kg, share, color) => _SessionBar(
          key: key,
          // One plan is in the heading, so its date is enough.
          title: samePlan ? date : s.name,
          date: samePlan ? null : date,
          unfinished: s.finished ? null : 'not finished',
          kg: kg,
          share: share,
          color: color,
        );
    return [
      _card(
        heading: samePlan ? '${c.newer.name}, total volume' : 'Total volume',
        olderKg: _volumeOf(c.older),
        newerKg: _volumeOf(c.newer),
        older: bar(c.older, olderDate),
        newer: bar(c.newer, newerDate),
        lines: [
          setsRepsLine(c.older, c.newer),
          if (c.same.isEmpty)
            'No exercises in both workouts, so totals only show how much you '
                'did.',
        ],
        neutral: c.same.isEmpty,
      ),
      const SizedBox(height: 8),
      for (final (i, e) in c.same.indexed)
        _ExerciseBlock(
          e,
          key: Key('compare-exercise-${e.newer.id}'),
          olderDate: olderDate,
          newerDate: newerDate,
          first: i == 0,
        ),
    ];
  }

  List<Widget> _weekContent() {
    final pair = _weekPair!;
    final now = widget.now;
    final w = weekSides(
      _all,
      pair.older,
      pair.newer,
      now,
      noPlan: {
        for (final s in widget.sessions)
          if (s.workout.planId == null) s.workout.id,
      },
    );
    final older = weekSession(
      w.sessions,
      pair.older.isAfter(pair.newer) ? pair.newer : pair.older,
    );
    final newer = weekSession(
      w.sessions,
      pair.older.isAfter(pair.newer) ? pair.older : pair.newer,
    );
    final c = compareWorkouts(older, newer);
    final olderName = weekName(c.older.start, now);
    final newerName = weekName(c.newer.start, now);
    Iterable<CompareSession> inWeek(CompareSession side) =>
        w.sessions.where((s) => weekStart(s.start) == side.start);
    _SessionBar Function(Key, double, double, Color) bar(
      CompareSession side,
      String name,
    ) =>
        (key, kg, share, color) => _SessionBar(
          key: key,
          title: name,
          date: null,
          // A week is not unfinished itself, and an open workout without sets
          // is in no figure.
          unfinished: inWeek(side).any((s) => !s.finished && canCompare(s))
              ? 'workout not finished'
              : null,
          kg: kg,
          share: share,
          color: color,
        );
    return [
      _card(
        heading: w.sameDays ? weekdayRange(now.weekday) : 'Whole weeks',
        olderKg: _volumeOf(c.older),
        newerKg: _volumeOf(c.newer),
        older: bar(c.older, olderName),
        newer: bar(c.newer, newerName),
        lines: [
          // Every workout, as History counts them.
          sessionsLine(
            inWeek(c.newer).length,
            inWeek(c.older).length,
            _inSentence(olderName),
          ),
        ],
        neutral: c.same.isEmpty,
      ),
      const SizedBox(height: 20),
      Padding(
        key: const Key('compare-plans'),
        padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHead('By plan'),
            for (final (i, p) in w.plans.indexed)
              _planRow(p, olderName, newerName, first: i == 0),
            if (w.toCome.isNotEmpty) ...[
              const SizedBox(height: 18),
              const SectionHead('Still to come'),
              for (final (i, p) in w.toCome.indexed)
                _PlanRow(
                  key: Key('compare-to-come-${p.name}'),
                  name: p.name,
                  detail: olderName,
                  value: '${fmtAmount(p.kg)} kg',
                  color: Tokens.text,
                  first: i == 0,
                ),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _planRow(
    WeekPlan p,
    String olderName,
    String newerName, {
    required bool first,
  }) {
    final older = p.olderKg;
    final newer = p.newerKg;
    String kg(double? v) => v == null ? noChange : fmtAmount(v);
    final diff = older == null || newer == null ? null : roundKg(newer - older);
    return _PlanRow(
      key: Key('compare-plan-${p.name}'),
      name: p.name,
      detail: '${kg(older)} → ${kg(newer)} kg',
      value: diff != null
          ? fmtChange(kg: diff)
          : p.later
          ? 'later ${_inSentence(olderName)}'
          : newer == null
          ? 'only ${_inSentence(olderName)}'
          : 'only ${_inSentence(newerName)}',
      small: diff == null,
      color: diff == null || diff == 0
          ? Tokens.muted
          : diff > 0
          ? Tokens.accent
          : Tokens.down,
      first: first,
    );
  }
}

Color _colorOf(Direction d) => switch (d) {
  Direction.up => Tokens.accent,
  Direction.down => Tokens.down,
  Direction.same || Direction.neutral => Tokens.muted,
};

/// One side in the card: name or date, volume and a bar for the volume.
class _SessionBar extends StatelessWidget {
  const _SessionBar({
    super.key,
    required this.title,
    required this.date,
    required this.unfinished,
    required this.kg,
    required this.share,
    required this.color,
  });

  final String title;

  /// Null when the title says it, as with a week.
  final String? date;

  /// Null when nothing is left open.
  final String? unfinished;
  final double kg;

  /// The length of the bar, 1 being the whole width.
  final double share;
  final Color color;

  static TextStyle get _style => TextStyle(
    fontSize: 15,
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
                Text(title, style: _style),
                if (date != null) Text(date!, style: _style),
                if (unfinished != null) Text(unfinished!, style: _style),
              ],
            ),
            Text('${fmtAmount(kg)} kg', style: _style),
          ],
        ),
        const SizedBox(height: 5),
        Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: share,
            child: Container(
              height: 14,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(7),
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
    required this.first,
  });

  final ExerciseComparison comparison;
  final String olderDate;
  final String newerDate;
  final bool first;

  /// "Volume 1,680 → 2,175 kg (+29%)". Without weights there is no volume, so
  /// the reps are the total.
  String? _total() {
    final rows = comparison.rows;
    final volume = rows.where((r) => r.label == 'Volume').firstOrNull;
    if (volume != null) {
      final percent = volumeChange(
        volumeKg(comparison.older.sets),
        volumeKg(comparison.newer.sets),
      ).percent;
      final share = percent == null || percent == 0
          ? ''
          : ' (${fmtSigned(percent)}%)';
      return 'Volume ${volume.before} → ${volume.after}$share';
    }
    final reps = rows.where((r) => r.label == 'Reps').firstOrNull;
    return reps == null ? null : 'Reps ${reps.before} → ${reps.after}';
  }

  @override
  Widget build(BuildContext context) {
    final best = comparison.rows.where((r) => r.label == 'Best set').firstOrNull;
    final total = _total();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: Tokens.side),
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        border: Border(
          top: first
              ? BorderSide.none
              : BorderSide(color: Tokens.line, width: 1.5),
        ),
      ),
      child: Column(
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
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (best != null) _Badge(best.change),
            ],
          ),
          const SizedBox(height: 12),
          _SetTable(
            comparison.sets,
            olderDate: olderDate,
            newerDate: newerDate,
          ),
          if (total != null) ...[
            const SizedBox(height: 8),
            Text(total, style: TextStyle(fontSize: 15, color: Tokens.muted)),
          ],
        ],
      ),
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

/// A plan in the week view: its name over [detail], with [value] on the right.
class _PlanRow extends StatelessWidget {
  const _PlanRow({
    super.key,
    required this.name,
    required this.detail,
    required this.value,
    required this.color,
    required this.first,
    this.small = false,
  });

  final String name;
  final String detail;
  final String value;
  final Color color;
  final bool first;

  /// Words rather than a number on the right.
  final bool small;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(
          top: first
              ? BorderSide.none
              : BorderSide(color: Tokens.line, width: 1.5),
        ),
      ),
      // Large text moves the value below.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: TextStyle(fontSize: 14, color: Tokens.muted),
              ),
            ],
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: small ? 14 : 20,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    ),
  );
}
