import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/exercise_catalogue.dart';
import '../db/database.dart';
import '../logic/format.dart';
import '../logic/lifts_up.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'widgets/display.dart';
import 'widgets/glass_card.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/round_back_button.dart';
import 'widgets/section_head.dart';
import 'widgets/segments.dart';
import 'widgets/sheet_row.dart';

const _ranges = <String, int>{'1W': 7, '1M': 30, '3M': 90, '6M': 182, '1Y': 365};

/// The range as the hero caption says it.
const _rangeNames = <String, String>{
  '1W': 'this week',
  '1M': 'past month',
  '3M': 'past 3 months',
  '6M': 'past 6 months',
  '1Y': 'past year',
};

class ProgressView extends ConsumerStatefulWidget {
  const ProgressView({super.key});

  @override
  ConsumerState<ProgressView> createState() => _ProgressViewState();
}

const _groupNames = <ExerciseCategory, String>{
  ExerciseCategory.push: 'Push',
  ExerciseCategory.pull: 'Pull',
  ExerciseCategory.legs: 'Legs',
};

ExerciseCategory _categoryOf(Exercise e) => ExerciseCategory.values.firstWhere(
  (c) => c.name == e.category,
  orElse: () => ExerciseCategory.push,
);

/// An exercise and its sessions inside the chosen range.
typedef _Entry = ({Exercise exercise, List<ExerciseSession> sessions});

/// The overview: every exercise you trained, by Push, Pull and Legs. A row
/// opens the exercise's own screen.
class _ProgressViewState extends ConsumerState<ProgressView> {
  ExerciseCategory? _group; // null = All
  String _range = '3M';

  void _open(Exercise e) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ExerciseDetail(exercise: e, range: _range),
      ),
    );
  }

  static const _title = Display('Progress', 44);

  /// The title, then one line of text where the lists would be.
  Widget _message(String text) =>
      PanelPage(top: _title, sheet: [_emptyText(text)]);

  Widget _emptyText(String text) => Padding(
    padding: const EdgeInsets.only(top: 40),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: Tokens.muted),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(progressOverviewProvider);
    final now = ref.watch(clockProvider)();
    return overview.when(
      loading: () => const PanelPage(top: _title, sheet: []),
      error: (e, _) => _message('Could not load progress: $e'),
      data: (all) {
        if (all.isEmpty) {
          return _message('Log a workout to see your progress.');
        }
        final from = now.subtract(Duration(days: _ranges[_range]!));
        final shown = <_Entry>[];
        var hidden = 0;
        for (final p in all) {
          if (_group != null && _categoryOf(p.exercise) != _group) continue;
          final inRange = [
            for (final s in p.sessions)
              if (!s.date.isBefore(from)) s,
          ];
          if (inRange.isEmpty) {
            hidden++;
          } else {
            shown.add((exercise: p.exercise, sessions: inRange));
          }
        }
        final groups = _group == null ? ExerciseCategory.values : [_group!];
        final compared = [
          for (final e in shown)
            if (e.sessions.length > 1) e,
        ];
        final baseline = [
          for (final e in shown)
            if (e.sessions.length == 1) e,
        ];
        return PanelPage(
          top: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _title,
              const SizedBox(height: 12),
              Segments<ExerciseCategory?>(
                values: const [null, ...ExerciseCategory.values],
                selected: _group,
                label: (g) => g == null ? 'All' : _groupNames[g]!,
                keyOf: (g) => Key('group-${g?.name ?? 'all'}'),
                onSelect: (g) => setState(() => _group = g),
              ),
              const SizedBox(height: 8),
              Segments<String>(
                values: _ranges.keys.toList(),
                selected: _range,
                label: (r) => r,
                onSelect: (r) => setState(() => _range = r),
              ),
            ],
          ),
          hero: shown.isEmpty ? null : _hero(shown),
          sheet: [
            if (shown.isEmpty)
              _emptyText(
                _group == null
                    ? 'No sessions in this range.'
                    : 'Nothing logged in ${_groupNames[_group]} in this range.',
              ),
            for (final g in groups)
              ..._section(g, [
                for (final e in compared)
                  if (_categoryOf(e.exercise) == g) e,
              ]),
            if (baseline.isNotEmpty) ...[
              Padding(
                key: const Key('section-baseline'),
                padding: const EdgeInsets.only(top: 14),
                child: SectionHead(
                  'Building a baseline',
                  // With large text it wraps, so the heading keeps its room.
                  trailing: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                    ),
                    child: const Text(
                      '1 session each',
                      textAlign: TextAlign.end,
                      style: _count,
                    ),
                  ),
                ),
              ),
              for (final e in baseline) _row(e),
            ],
            if (hidden > 0 && shown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Text(
                  hidden == 1
                      ? '1 more exercise not trained in this range.'
                      : '$hidden more exercises not trained in this range.',
                  key: const Key('hidden-note'),
                  style: _count,
                ),
              ),
          ],
        );
      },
    );
  }

  static const _count = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: Tokens.muted,
  );

  /// How many lifts went up in the chosen group and range, and up to three.
  Widget _hero(List<_Entry> shown) {
    final ups = liftsUp([
      for (final e in shown)
        (
          id: e.exercise.id,
          bodyweight: e.exercise.equipment == 'Bodyweight',
          sessions: e.sessions,
        ),
    ]);
    final exercises = {for (final e in shown) e.exercise.id: e.exercise};
    final group = _group == null ? 'All lifts' : _groupNames[_group]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCaption('$group, ${_rangeNames[_range]}', ''),
        Display(
          ups.isEmpty
              ? 'No lifts up yet'
              : ups.length == 1
              ? '1 lift up'
              : '${ups.length} lifts up',
          64,
          color: Tokens.accent,
          textKey: const Key('lifts-up'),
        ),
        if (ups.isNotEmpty) const SizedBox(height: 10),
        for (final up in ups.take(3))
          _HeroLift(
            key: Key('hero-lift-${up.id}'),
            exercise: exercises[up.id]!,
            up: up,
          ),
      ],
    );
  }

  /// The lifts of one group with two or more sessions.
  List<Widget> _section(ExerciseCategory g, List<_Entry> rows) {
    if (rows.isEmpty) return const [];
    final header = _group == null;
    return [
      if (header)
        Padding(
          key: Key('section-${g.name}'),
          padding: const EdgeInsets.only(top: 14),
          child: SectionHead(
            _groupNames[g]!,
            trailing: Text(
              rows.length == 1 ? '1 exercise' : '${rows.length} exercises',
              style: _count,
            ),
          ),
        ),
      for (var i = 0; i < rows.length; i++)
        _row(rows[i], first: i == 0 && !header),
    ];
  }

  /// One exercise: name, muscle and estimated 1RM, the best set and, with two
  /// sessions or more, the change.
  Widget _row(_Entry entry, {bool first = false}) {
    final e = entry.exercise;
    final bw = e.equipment == 'Bodyweight';
    final sets = [for (final s in entry.sessions) ...s.sets];
    final oneRm = bestOneRepMax(sets);
    final change = entry.sessions.length < 2
        ? null
        : _changeText(entry.sessions);
    return SheetRow(
      e.name,
      bw || oneRm <= 0
          ? '${e.muscle} · ${sets.length} sets'
          : '${e.muscle} · 1RM ${fmtKg((oneRm * 2).round() / 2)} kg',
      key: Key('progress-row-${e.id}'),
      value: fmtSet(bestSet(sets)!, bodyweight: bw),
      valueCaption: change,
      valueCaptionColor: change == null
          ? null
          : change.startsWith('+')
          ? Tokens.accent
          : change.startsWith('−')
          ? Tokens.coral
          : null,
      onTap: () => _open(e),
      first: first,
    );
  }
}

/// The change of the best set over the range: "+5 kg", or at the same weight
/// "+3 reps" or "same". Needs two sessions.
String _changeText(List<ExerciseSession> sessions) {
  final first = bestSet(sessions.first.sets)!;
  final last = bestSet(sessions.last.sets)!;
  final kg = roundKg(last.weightKg - first.weightKg);
  return kg != 0
      ? fmtChange(kg: kg)
      : fmtChange(reps: last.reps - first.reps);
}

/// One lift that went up: its name and sets, and how much on the right.
class _HeroLift extends StatelessWidget {
  const _HeroLift({super.key, required this.exercise, required this.up});

  final Exercise exercise;
  final LiftUp up;

  @override
  Widget build(BuildContext context) {
    final bw = exercise.equipment == 'Bodyweight';
    // "+5 kg": the number is large, the unit small.
    final space = up.change.lastIndexOf(' ');
    const small = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: Tokens.accent,
    );
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.only(top: 10, bottom: 8),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Tokens.accent, width: 2)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exercise.name,
                      style: small.copyWith(fontSize: 17),
                    ),
                    Text(
                      '${fmtSet(up.before, bodyweight: bw)} → '
                      '${fmtSet(up.after, bodyweight: bw)}',
                      style: small,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * 0.42,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        up.change.substring(0, space),
                        style: small.copyWith(
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.26,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(up.change.substring(space + 1), style: small),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One pill with equal-width segments, for the range tabs of the exercise
/// screen.
class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelect,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      radius: 16,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: GestureDetector(
                onTap: () => onSelect(v),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: v == selected
                        ? Tokens.green.withValues(alpha: 0.22)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    label(v),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: v == selected ? Tokens.green : Tokens.soft,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ExerciseDetail extends StatefulWidget {
  const _ExerciseDetail({required this.exercise, required this.range});

  final Exercise exercise;
  final String range;

  @override
  State<_ExerciseDetail> createState() => _ExerciseDetailState();
}

class _ExerciseDetailState extends State<_ExerciseDetail> {
  late String _range = widget.range;

  @override
  Widget build(BuildContext context) {
    final e = widget.exercise;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: RoundBackButton(key: Key('detail-back')),
            ),
            const SizedBox(height: 4),
            Text(
              e.name,
              key: const Key('detail-title'),
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
              ),
            ),
            Text(
              '${e.muscle} · ${e.equipment} · step ${fmtKg(stepForEquipment(e.equipment))} kg',
              style: const TextStyle(color: Tokens.muted, fontSize: 14),
            ),
            const SizedBox(height: 14),
            _RangeChips(
              selected: _range,
              onSelect: (r) => setState(() => _range = r),
            ),
            const SizedBox(height: 14),
            _Body(exercise: e, days: _ranges[_range]!),
          ],
        ),
      ),
    );
  }
}

class _RangeChips extends StatelessWidget {
  const _RangeChips({required this.selected, required this.onSelect});

  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => _Segmented<String>(
    values: _ranges.keys.toList(),
    selected: selected,
    label: (r) => r,
    onSelect: onSelect,
  );
}

class _Body extends ConsumerWidget {
  const _Body({required this.exercise, required this.days});

  final Exercise exercise;
  final int days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(exerciseSessionsProvider(exercise.id));
    final now = ref.watch(clockProvider)();
    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Text('Could not load: $e'),
      data: (all) {
        final bw = exercise.equipment == 'Bodyweight';
        final from = now.subtract(Duration(days: days));
        final inRange = [
          for (final s in all)
            if (!s.date.isBefore(from)) s,
        ];
        final history = _HistoryCard(sessions: all, today: now, bodyweight: bw);
        if (inRange.isEmpty) {
          return Column(
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'No sessions in this range.',
                    style: TextStyle(color: Tokens.muted),
                  ),
                ),
              ),
              history,
            ],
          );
        }
        final sets = [for (final s in inRange) ...s.sets];
        final best = bestSet(sets)!;
        final oneRm = bestOneRepMax(sets);
        final step = stepForEquipment(exercise.equipment);
        final target = nextTarget(all.last.sets, step: step)!;
        final hitTop = target.reps == minReps;
        final lastWeight = hitTop
            ? target.weightKg - step
            : target.weightKg;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCard(
              padding: const EdgeInsets.fromLTRB(8, 16, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(left: 12, bottom: 12),
                    child: Text(
                      'TOP SET WEIGHT (KG)',
                      style: TextStyle(
                        color: Tokens.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 200,
                    child: _Chart(
                      key: const Key('progress-chart'),
                      sessions: inRange,
                      today: now,
                      target: target,
                    ),
                  ),
                  if (inRange.length == 1)
                    const Padding(
                      padding: EdgeInsets.only(left: 12, top: 8),
                      child: Text(
                        'Only one session in this range. '
                        'The line starts with the second.',
                        key: Key('one-session-hint'),
                        style: TextStyle(color: Tokens.muted, fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Stretch, so the three boxes are as tall as the tallest.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Tile(
                    'BEST SET',
                    '${fmtLoad(best.weightKg, bodyweight: bw)} × ${best.reps}',
                  ),
                  const SizedBox(width: 10),
                  _Tile(
                    'EST. 1RM',
                    // Bodyweight sets store only the added weight, so a 1RM
                    // from them would be far too low.
                    bw || oneRm <= 0
                        ? '—'
                        : '${fmtKg((oneRm * 2).round() / 2)} kg',
                  ),
                  const SizedBox(width: 10),
                  _Tile('VOLUME', '${fmtThousands(volumeKg(sets))} kg'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'NEXT TARGET',
                    style: TextStyle(
                      color: Tokens.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${fmtLoad(target.weightKg, bodyweight: bw)} × ${target.reps}',
                    style: const TextStyle(
                      color: Tokens.green,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  // Room for two lines, so the card is the same height for
                  // every exercise whatever the message says.
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(20) * 2,
                    child: Text(
                      hitTop
                          ? 'You hit 3 × 10 at ${fmtLoad(lastWeight, bodyweight: bw)}. '
                                'Add ${fmtKg(step)} kg and restart at 8 reps.'
                          : 'Keep ${fmtLoad(lastWeight, bodyweight: bw)} and aim for 10 reps on every set.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Tokens.soft,
                        fontSize: 14,
                        height: 20 / 14,
                      ),
                    ),
                  ),
                ],
              ),
              ),
            ),
            const SizedBox(height: 12),
            history,
            const SizedBox(height: 12),
            _WeeklyCard(
              key: ValueKey(days),
              sessions: all,
              today: now,
              days: days,
            ),
          ],
        );
      },
    );
  }
}

/// Every session of the exercise, newest first, whatever range is chosen.
class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.sessions,
    required this.today,
    required this.bodyweight,
  });

  /// Oldest first.
  final List<ExerciseSession> sessions;
  final DateTime today;
  final bool bodyweight;

  /// "Fri 11 Dec", with the year when it is not this one.
  String _date(DateTime d) => d.year == today.year
      ? fmtDayDate(d)
      : '${fmtDayDate(d)} ${d.year}';

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('history-card'),
      width: double.infinity,
      child: GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'PAST SESSIONS',
              style: TextStyle(
                color: Tokens.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            for (final s in sessions.reversed) ...[
              const SizedBox(height: 12),
              Text(
                _date(s.date),
                style: const TextStyle(color: Tokens.muted, fontSize: 13),
              ),
              Text(
                fmtSets(s.sets, bodyweight: bodyweight),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _Metric { volume, sets, sessions }

/// Volume, sets or sessions per week (per day for 1W), Monday to Sunday.
class _WeeklyCard extends StatefulWidget {
  const _WeeklyCard({
    super.key,
    required this.sessions,
    required this.today,
    required this.days,
  });

  final List<ExerciseSession> sessions;
  final DateTime today;
  final int days;

  @override
  State<_WeeklyCard> createState() => _WeeklyCardState();
}

class _WeeklyCardState extends State<_WeeklyCard> {
  static const _chartHeight = 150.0;

  _Metric _metric = _Metric.volume;
  int? _selected; // null = the current week

  bool get _daily => widget.days <= 7;

  num _value(PeriodTotals t) => switch (_metric) {
    _Metric.volume => t.volumeKg,
    _Metric.sets => t.sets,
    _Metric.sessions => t.sessions,
  };

  String _fmt(num v) => switch (_metric) {
    _Metric.volume => '${fmtThousands(v.toDouble())} kg',
    _Metric.sets => v == 1 ? '1 set' : '$v sets',
    _Metric.sessions => v == 1 ? '1 session' : '$v sessions',
  };

  /// Whole numbers only: half a session gets no label.
  String _axis(num v) =>
      v == v.roundToDouble() ? fmtThousands(v.toDouble()) : '';

  /// A round number at or above [max] for the top of the chart.
  num _top(num max) {
    final step = switch (_metric) {
      _Metric.volume => 1000,
      _Metric.sets => 4,
      _Metric.sessions => 1,
    };
    final top = (max / step).ceil() * step;
    return top < step ? step : top;
  }

  String _dayText(DateTime d) => '${d.day} ${months[d.month - 1]}';

  @override
  Widget build(BuildContext context) {
    final totals = _daily
        ? dailyTotals(widget.sessions, widget.today)
        : weeklyTotals(widget.sessions, widget.today, (widget.days / 7).ceil());
    // The bar for today (1W) or for this week.
    final last = _daily ? widget.today.weekday - 1 : totals.length - 1;
    final sel = _selected ?? last;
    final values = [for (final t in totals) _value(t)];
    final top = _top(values.reduce((a, b) => a > b ? a : b));
    final chosen = totals[sel];

    final String when;
    if (_daily) {
      when = sel == last
          ? '${fmtDayDate(chosen.start)} (today)'
          : fmtDayDate(chosen.start);
    } else {
      when =
          'Week of ${_dayText(chosen.start)}${sel == last ? ', so far' : ''}';
    }

    return GlassCard(
      key: const Key('weekly-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _daily ? 'THIS WEEK, DAY BY DAY' : 'PER WEEK, MON TO SUN',
            style: const TextStyle(
              color: Tokens.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (m, label) in [
                (_Metric.volume, 'Volume'),
                (_Metric.sets, 'Sets'),
                (_Metric.sessions, 'Sessions'),
              ])
                GestureDetector(
                  key: Key('metric-${m.name}'),
                  onTap: () => setState(() => _metric = m),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: m == _metric
                          ? Tokens.green.withValues(alpha: 0.22)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: m == _metric
                            ? Tokens.green
                            : const Color(0x2EFFFFFF),
                      ),
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: m == _metric ? Tokens.green : Tokens.soft,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _fmt(values[sel]),
            key: const Key('weekly-readout'),
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
          ),
          Text(
            when,
            key: const Key('weekly-when'),
            style: const TextStyle(fontSize: 13, color: Tokens.muted),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: _chartHeight,
            child: Stack(
              children: [
                for (final (y, label) in [
                  (0.0, _axis(top)),
                  (_chartHeight / 2, _axis(top / 2)),
                ])
                  Positioned(
                    left: 0,
                    right: 0,
                    top: y,
                    child: Container(
                      height: 1,
                      color: Tokens.hairline,
                      alignment: Alignment.topLeft,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        maxHeight: 20,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            label,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Tokens.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 42,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < totals.length; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            label:
                                '${_daily ? fmtDayDate(totals[i].start) : 'Week of ${_dayText(totals[i].start)}'}: ${_fmt(values[i])}',
                            child: GestureDetector(
                              key: Key('weekly-bar-$i'),
                              onTap: () => setState(() => _selected = i),
                              behavior: HitTestBehavior.opaque,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: totals.length > 30
                                        ? 1
                                        : (totals.length > 10 ? 2 : 4),
                                  ),
                                  child: Container(
                                    height: values[i] == 0
                                        ? 2
                                        : (values[i] / top * (_chartHeight - 2))
                                              .clamp(4.0, _chartHeight),
                                    decoration: BoxDecoration(
                                      color: values[i] == 0
                                          ? const Color(0x2EFFFFFF)
                                          : i == sel
                                          ? Tokens.green
                                          : Tokens.green.withValues(
                                              alpha: i == last ? 0.3 : 0.62,
                                            ),
                                      border: i == last && values[i] > 0
                                          ? Border.all(
                                              color: Tokens.green,
                                              width: 1.5,
                                            )
                                          : null,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(4),
                                        bottom: Radius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 42),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _daily
                      ? 'Mon'
                      : _dayText(totals.first.start),
                  style: const TextStyle(fontSize: 11, color: Tokens.muted),
                ),
                Text(
                  _daily ? 'Sun' : 'This week',
                  style: const TextStyle(fontSize: 11, color: Tokens.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(height: 1, color: Tokens.hairline),
          const SizedBox(height: 12),
          Text(
            _summary(totals, values),
            key: const Key('weekly-summary'),
            style: const TextStyle(
              color: Tokens.soft,
              fontSize: 14,
              height: 20 / 14,
            ),
          ),
        ],
      ),
    );
  }

  String _summary(List<PeriodTotals> totals, List<num> values) {
    final last = values.length - 1;
    if (_daily) {
      final sessions = totals.fold(0, (a, t) => a + t.sessions);
      final total = values.fold<num>(0, (a, b) => a + b);
      return switch (_metric) {
        _Metric.sessions =>
          sessions == 1 ? '1 session this week.' : '$sessions sessions this week.',
        _ =>
          'This week so far ${_fmt(total)} over '
              '${sessions == 1 ? '1 session' : '$sessions sessions'}.',
      };
    }
    final cur = values[last];
    final prev = values[last - 1];
    final done = [
      for (var i = 0; i < last; i++)
        if (values[i] > 0) values[i],
    ];
    final avg = done.isEmpty
        ? 0
        : done.fold<num>(0, (a, b) => a + b) / done.length;
    final pct = prev > 0 ? ((cur - prev) / prev * 100).round() : null;
    final change = pct == null ? '' : ' (${pct >= 0 ? '+' : ''}$pct%)';
    final text =
        'This week ${_fmt(cur)} vs ${_fmt(prev)} last week$change.';
    return done.isEmpty
        ? text
        : '$text Average of the weeks you trained: ${_fmt(avg.round())}.';
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Tokens.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 6),
            // One line: a long value shrinks instead of wrapping.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The weight axis for values from [low] to [high]: ends on whole steps, with
/// room above and below, and at most five steps.
({double min, double max, double step}) weightAxis(double low, double high) {
  for (final step in const [2.5, 5.0, 10.0, 20.0, 25.0, 50.0, 100.0, 250.0]) {
    var min = (low / step).floor() * step;
    if (min == low && min > 0) min -= step;
    var max = (high / step).ceil() * step;
    if (max == high) max += step;
    if ((max - min) / step <= 5) return (min: min, max: max, step: step);
  }
  return (min: 0, max: (high / 500).ceil() * 500, step: 500);
}

/// Top-set weight per session, plus a dashed point for the next target. The
/// chart starts at the first session shown and ends just after today.
class _Chart extends StatelessWidget {
  const _Chart({
    super.key,
    required this.sessions,
    required this.today,
    required this.target,
  });

  final List<ExerciseSession> sessions;
  final DateTime today;
  final Target target;

  DateTime get _start => sessions.first.date;

  double _x(DateTime d) => d.difference(_start).inMinutes / 1440.0;

  String _dateAt(double x) {
    final d = _start.add(Duration(minutes: (x * 1440).round()));
    return '${d.day} ${months[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final spots = [
      for (final s in sessions) FlSpot(_x(s.date), bestSet(s.sets)!.weightKg),
    ];
    final now = math.max(_x(today), spots.last.x);
    // The next session sits a little after today.
    final gap = math.max(1.0, now * 0.06);
    final next = FlSpot(now + gap, target.weightKg);
    // Up to four dates, at least a day apart, none after today.
    final dateStep = math.max(1.0, now / 3);
    final weights = [...spots.map((s) => s.y), next.y];
    final axis = weightAxis(
      weights.reduce(math.min),
      weights.reduce(math.max),
    );

    return LineChart(
      LineChartData(
        minX: -gap / 2,
        maxX: next.x + gap / 2,
        minY: axis.min,
        maxY: axis.max,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: axis.step,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: Tokens.hairline, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: MediaQuery.textScalerOf(context).scale(11) + 16,
              interval: dateStep,
              minIncluded: false,
              maxIncluded: false,
              getTitlesWidget: (v, meta) => v < -0.01 || v > now + 0.01
                  ? const SizedBox.shrink()
                  : SideTitleWidget(
                      meta: meta,
                      fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                      child: Text(
                        _dateAt(v),
                        style: const TextStyle(
                          color: Tokens.muted,
                          fontSize: 11,
                        ),
                      ),
                    ),
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              interval: axis.step,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  fmtKg(v),
                  style: const TextStyle(color: Tokens.muted, fontSize: 11),
                ),
              ),
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: Tokens.green,
            barWidth: 3,
            dotData: const FlDotData(),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Tokens.green.withValues(alpha: 0.35),
                  Tokens.green.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          LineChartBarData(
            spots: [spots.last, next],
            color: Tokens.coral,
            barWidth: 2,
            dashArray: [6, 5],
            dotData: FlDotData(checkToShowDot: (s, _) => s == next),
          ),
        ],
      ),
    );
  }
}
