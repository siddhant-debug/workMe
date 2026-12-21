import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'widgets/glass_card.dart';

const _ranges = <String, int>{'1W': 7, '1M': 30, '3M': 90, '6M': 182, '1Y': 365};

class ProgressView extends ConsumerStatefulWidget {
  const ProgressView({super.key});

  @override
  ConsumerState<ProgressView> createState() => _ProgressViewState();
}

class _ProgressViewState extends ConsumerState<ProgressView> {
  int? _exerciseId; // null = the most recently trained
  String _range = '3M';

  Future<void> _pick(List<Exercise> logged) async {
    final id = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xFF101412),
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in logged)
              ListTile(
                title: Text(e.name),
                subtitle: Text(e.muscle),
                onTap: () => Navigator.of(sheet).pop(e.id),
              ),
          ],
        ),
      ),
    );
    if (id != null) setState(() => _exerciseId = id);
  }

  @override
  Widget build(BuildContext context) {
    final logged = ref.watch(loggedExercisesProvider);
    return logged.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Center(child: Text('Could not load progress: $e')),
      data: (list) {
        if (list.isEmpty) {
          return const Center(
            child: Text(
              'Log a workout to see your progress.',
              style: TextStyle(color: Tokens.muted),
            ),
          );
        }
        final current = list.firstWhere(
          (e) => e.id == _exerciseId,
          orElse: () => list.first,
        );
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
          children: [
            _Picker(name: current.name, onTap: () => _pick(list)),
            const SizedBox(height: 14),
            _RangeChips(
              selected: _range,
              onSelect: (r) => setState(() => _range = r),
            ),
            const SizedBox(height: 14),
            _Body(exercise: current, days: _ranges[_range]!),
          ],
        );
      },
    );
  }
}

class _Picker extends StatelessWidget {
  const _Picker({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('exercise-picker'),
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Icon(Icons.keyboard_arrow_down, color: Tokens.muted),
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
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final r in _ranges.keys)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () => onSelect(r),
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: r == selected
                      ? Tokens.green.withValues(alpha: 0.22)
                      : Tokens.glassFill,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: r == selected ? Tokens.green : Tokens.glassBorder,
                  ),
                ),
                child: Text(
                  r,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: r == selected ? Tokens.green : Tokens.soft,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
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
        if (inRange.isEmpty) {
          return const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(
              child: Text(
                'No sessions in this range.',
                style: TextStyle(color: Tokens.muted),
              ),
            ),
          );
        }
        final sets = [for (final s in inRange) ...s.sets];
        final best = bestSet(sets)!;
        final oneRm = sets.map(estimatedOneRepMax).reduce(math.max);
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
                      start: from,
                      days: days,
                      target: target,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _Tile(
                  'BEST SET',
                  '${fmtLoad(best.weightKg, bodyweight: bw)} × ${best.reps}',
                ),
                const SizedBox(width: 10),
                _Tile(
                  'EST. 1RM',
                  oneRm <= 0 ? '—' : '${fmtKg((oneRm * 2).round() / 2)} kg',
                ),
                const SizedBox(width: 10),
                _Tile('VOLUME', '${fmtThousands(volumeKg(sets))} kg'),
              ],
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
                                'Add 2.5 kg and restart at 8 reps.'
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

  String _axis(num v) =>
      _metric == _Metric.volume ? fmtThousands(v.toDouble()) : '$v';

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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: m == _metric
                          ? Tokens.green.withValues(alpha: 0.22)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: m == _metric
                            ? Tokens.green
                            : const Color(0x2EFFFFFF),
                      ),
                    ),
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
            Text(
              value,
              maxLines: 2,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Top-set weight per session, plus a dashed point for the next target.
class _Chart extends StatelessWidget {
  const _Chart({
    super.key,
    required this.sessions,
    required this.start,
    required this.days,
    required this.target,
  });

  final List<ExerciseSession> sessions;
  final DateTime start;
  final int days;
  final Target target;

  double _x(DateTime d) => d.difference(start).inMinutes / 1440.0;

  @override
  Widget build(BuildContext context) {
    final spots = [
      for (final s in sessions) FlSpot(_x(s.date), bestSet(s.sets)!.weightKg),
    ];
    // The next session sits a little after today.
    final next = FlSpot(days + 3.0, target.weightKg);
    final weights = [...spots.map((s) => s.y), next.y];
    final low = weights.reduce(math.min);
    final high = weights.reduce(math.max);
    final pad = math.max(2.5, (high - low) * 0.2);
    final minY = math.max(0.0, low - pad);
    final maxY = high + pad;

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: days + 4.0,
        minY: minY,
        maxY: maxY,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: (maxY - minY) / 4,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: Tokens.hairline, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              interval: (maxY - minY) / 4,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  fmtKg((v * 2).round() / 2),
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
