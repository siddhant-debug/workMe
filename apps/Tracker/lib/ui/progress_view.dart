import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/best_day.dart';
import '../logic/chart_dates.dart';
import '../logic/format.dart';
import '../logic/lifts_up.dart';
import '../logic/plan_tabs.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'first_workout_button.dart';
import 'widgets/display.dart';
import 'widgets/empty_page.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/plan_tabs_row.dart';
import 'widgets/round_back_button.dart';
import 'widgets/section_head.dart';
import 'widgets/segments.dart';
import 'widgets/set_tokens.dart';
import 'widgets/sheet_row.dart';
import 'widgets/swipe_tabs.dart';

const _ranges = <String, int>{
  '1W': 7,
  '1M': 30,
  '3M': 90,
  '6M': 182,
  '1Y': 365,
};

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

/// The chosen range as one button, with all the ranges in a drop-down.
class _RangeMenu extends StatelessWidget {
  const _RangeMenu({required this.selected, required this.onSelect});

  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const Key('range-menu'),
      tooltip: 'Time range',
      initialValue: selected,
      position: PopupMenuPosition.under,
      onSelected: onSelect,
      itemBuilder: (_) => [
        for (final r in _ranges.keys)
          PopupMenuItem<String>(
            key: Key('range-$r'),
            value: r,
            child: Text(
              r,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: r == selected ? Tokens.accent : Tokens.text,
              ),
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.only(left: 16, right: 10),
        decoration: BoxDecoration(
          color: Tokens.control,
          borderRadius: BorderRadius.circular(Tokens.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              selected,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Tokens.text,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.expand_more, size: 20, color: Tokens.muted),
          ],
        ),
      ),
    );
  }
}

/// The line that is not there yet: its first dot and a dashed way up.
class _LinePainter extends CustomPainter {
  const _LinePainter(this.dot, this.dash, this.base);

  final Color dot;
  final Color dash;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on 340 × 160 and stretched to the width.
    Offset at(double x, double y) => Offset(x * size.width / 340, y);
    Paint stroke(Color c, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = c;
    canvas
      ..drawLine(at(10, 140), at(330, 140), stroke(base, 2))
      ..drawPath(
        dashes(
          Path()..addPolygon([
            at(20, 120),
            at(120, 96),
            at(220, 70),
            at(320, 30),
          ], false),
        ),
        stroke(dash, 3),
      )
      ..drawCircle(at(20, 120), 9, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.dot != dot || old.dash != dash || old.base != base;
}

/// An exercise and its sessions inside the chosen range.
typedef _Entry = ({Exercise exercise, List<ExerciseSession> sessions});

/// The overview: every exercise you trained, by body part, or those of one of
/// your plans. A row opens the exercise's own screen.
class _ProgressViewState extends ConsumerState<ProgressView> {
  int? _planId; // null = All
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
      style: TextStyle(color: Tokens.muted),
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
          return EmptyPage(
            key: const Key('progress-empty'),
            top: _title,
            art: SizedBox(
              height: 160,
              child: CustomPaint(
                painter: _LinePainter(Tokens.accent, Tokens.muted, Tokens.line),
              ),
            ),
            title: 'Your line starts here',
            text:
                'The first workout puts a dot on it. The second shows if you '
                'went up.',
            actions: const [FirstWorkoutButton()],
          );
        }
        final from = now.subtract(Duration(days: _ranges[_range]!));
        final tabs = ref.watch(planTabsProvider).value ?? const <PlanTab>[];
        // Null when All is chosen, or the chosen plan is gone.
        final tab = tabs.where((t) => t.planId == _planId).firstOrNull;
        final shown = <_Entry>[];
        var hidden = 0;
        // A plan's exercises come in the plan's order.
        final of = {for (final p in all) p.exercise.id: p};
        for (final p
            in tab == null
                ? all
                : [for (final id in tab.exerciseIds) ?of[id]]) {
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
        // A history that starts inside the range says since when. It counts
        // every exercise of the tab, trained in the range or not.
        final first = [
          for (final p in all)
            if (tab == null || tab.exerciseIds.contains(p.exercise.id))
              for (final s in p.sessions) s.date,
        ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
        final span = _range != '1W' && first != null && first.isAfter(from)
            ? 'since ${first.day} ${months[first.month - 1]}'
            : _rangeNames[_range]!;
        final compared = [
          for (final e in shown)
            if (e.sessions.length > 1) e,
        ];
        final baseline = [
          for (final e in shown)
            if (e.sessions.length == 1) e,
        ];
        final page = PanelPage(
          top: PageColumn(
            children: [
              Row(
                children: [
                  const Expanded(child: _title),
                  const SizedBox(width: 12),
                  _RangeMenu(
                    selected: _range,
                    onSelect: (r) => setState(() => _range = r),
                  ),
                ],
              ),
              if (PlanTabsRow.shows(tabs)) ...[
                const SizedBox(height: 12),
                PlanTabsRow(
                  tabs,
                  selected: tab?.planId,
                  onSelect: (id) => setState(() => _planId = id),
                ),
              ],
            ],
          ),
          hero: shown.isEmpty ? null : _hero(shown, tab?.name, span),
          sheet: [
            if (shown.isEmpty)
              _emptyText(
                tab == null
                    ? 'No sessions in this range.'
                    : 'Nothing logged in ${tab.name} in this range.',
              ),
            if (tab == null)
              for (final g in muscleGroups)
                ..._section(g, [
                  for (final e in compared)
                    if (muscleGroup(e.exercise.muscle) == g) e,
                ])
            else
              for (var i = 0; i < compared.length; i++)
                _row(compared[i], first: i == 0),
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
                    child: Text(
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
        return SwipeTabs(
          tabs,
          selected: tab?.planId,
          onSelect: (id) => setState(() => _planId = id),
          child: page,
        );
      },
    );
  }

  static TextStyle get _count => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: Tokens.muted,
  );

  /// How many lifts went up in the chosen plan and range, and each of them.
  Widget _hero(List<_Entry> shown, String? plan, String span) {
    final ups = liftsUp([
      for (final e in shown)
        (
          id: e.exercise.id,
          bodyweight: e.exercise.equipment == 'Bodyweight',
          sessions: e.sessions,
        ),
    ]);
    final exercises = {for (final e in shown) e.exercise.id: e.exercise};
    final group = plan ?? 'All lifts';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCaption('$group, $span', ''),
        Display(
          ups.isEmpty
              ? 'No lifts up yet'
              : ups.length == 1
              ? '1 lift up'
              : '${ups.length} lifts up',
          64,
          color: Tokens.heroAccent,
          textKey: const Key('lifts-up'),
        ),
        if (ups.isNotEmpty) const SizedBox(height: 10),
        if (ups.isNotEmpty)
          _LiftList(
            // Another tab or range starts at the top again.
            key: ValueKey((plan, _range)),
            rows: [
              for (final up in ups)
                _HeroLift(
                  key: Key('hero-lift-${up.id}'),
                  exercise: exercises[up.id]!,
                  up: up,
                ),
            ],
          ),
      ],
    );
  }

  /// The lifts of one body part with two or more sessions, under its name.
  List<Widget> _section(String group, List<_Entry> rows) {
    if (rows.isEmpty) return const [];
    return [
      Padding(
        key: Key('section-${group.toLowerCase()}'),
        padding: const EdgeInsets.only(top: 14),
        child: SectionHead(
          group,
          trailing: Text(
            rows.length == 1 ? '1 exercise' : '${rows.length} exercises',
            style: _count,
          ),
        ),
      ),
      for (final row in rows) _row(row),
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
          ? Tokens.down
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
  return kg != 0 ? fmtChange(kg: kg) : fmtChange(reps: last.reps - first.reps);
}

/// The lifts in the card. More than [_shown] scroll inside it, so the card
/// keeps its height however many went up.
class _LiftList extends StatefulWidget {
  const _LiftList({super.key, required this.rows});

  final List<Widget> rows;

  @override
  State<_LiftList> createState() => _LiftListState();
}

class _LiftListState extends State<_LiftList> {
  static const _shown = 3;
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widget.rows,
    );
    if (widget.rows.length <= _shown) return rows;
    // A row is two lines of text and its padding. Half of the next one shows,
    // so it reads as a list to scroll.
    final row = 20 + MediaQuery.textScalerOf(context).scale(44);
    return ConstrainedBox(
      key: const Key('lifts-scroll'),
      constraints: BoxConstraints(maxHeight: row * (_shown + 0.5)),
      child: RawScrollbar(
        controller: _controller,
        thumbVisibility: true,
        thumbColor: Tokens.heroAccent,
        thickness: 3,
        radius: const Radius.circular(2),
        child: SingleChildScrollView(
          controller: _controller,
          // Keeps the figures clear of the scrollbar.
          padding: const EdgeInsets.only(right: 10),
          child: rows,
        ),
      ),
    );
  }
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
    final small = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: Tokens.heroAccent,
    );
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.only(top: 10, bottom: 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Tokens.heroAccent, width: 2)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(exercise.name, style: small.copyWith(fontSize: 17)),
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

/// One exercise: the best set and the chart on top, then the range, the
/// numbers, the weeks and every past session.
class _ExerciseDetail extends ConsumerStatefulWidget {
  const _ExerciseDetail({required this.exercise, required this.range});

  final Exercise exercise;
  final String range;

  @override
  ConsumerState<_ExerciseDetail> createState() => _ExerciseDetailState();
}

class _ExerciseDetailState extends ConsumerState<_ExerciseDetail> {
  late String _range = widget.range;

  @override
  Widget build(BuildContext context) {
    final e = widget.exercise;
    final async = ref.watch(exerciseSessionsProvider(e.id));
    final now = ref.watch(clockProvider)();
    final all = async.value;
    final days = _ranges[_range]!;
    final from = now.subtract(Duration(days: days));
    final inRange = [
      for (final s in all ?? const <ExerciseSession>[])
        if (!s.date.isBefore(from)) s,
    ];
    final bw = e.equipment == 'Bodyweight';
    final step = stepForEquipment(e.equipment);
    final prefs = ref.watch(prefsProvider).value ?? const AppPrefs();
    final target = inRange.isEmpty
        ? null
        : prefs.target(all!.last.sets, step)!;

    return Scaffold(
      body: PanelPage(
        bottomInset: 40,
        top: _top(e, step),
        hero: target == null ? null : _hero(inRange, now, target, bw),
        sheet: [
          Segments<String>(
            values: _ranges.keys.toList(),
            selected: _range,
            label: (r) => r,
            onSelect: (r) => setState(() => _range = r),
          ),
          if (async.hasError) Text('Could not load: ${async.error}'),
          if (all != null) ...[
            if (target == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Text(
                  'No sessions in this range.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Tokens.muted),
                ),
              )
            else ...[
              const SizedBox(height: 8),
              ..._numbers(inRange, all.last.sets, target, prefs, step, bw),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _WeeklyCard(
                  key: ValueKey(days),
                  sessions: all,
                  today: now,
                  days: days,
                ),
              ),
            ],
            ..._history(all, now, bw),
          ],
        ],
      ),
    );
  }

  Widget _top(Exercise e, double step) {
    final small = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: Tokens.muted,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const RoundBackButton(key: Key('detail-back')),
            const SizedBox(width: 12),
            Expanded(child: Text('${e.muscle} · ${e.equipment}', style: small)),
            const SizedBox(width: 12),
            Text('step ${fmtKg(step)} kg', style: small),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          e.name,
          key: const Key('detail-title'),
          style: const TextStyle(
            fontSize: 44,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.54,
            height: 1.05,
          ),
        ),
      ],
    );
  }

  /// The best set of the range, its day, the change and the chart.
  Widget _hero(
    List<ExerciseSession> inRange,
    DateTime now,
    Target target,
    bool bw,
  ) {
    final best = bestSet([for (final s in inRange) ...s.sets])!;
    final day = bestSetDate(inRange)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCaption(
          'Best set, ${day.day} ${months[day.month - 1]}',
          inRange.length < 2 ? '' : _changeText(inRange),
        ),
        Display(
          '${fmtLoad(best.weightKg, bodyweight: bw)} × ${best.reps}',
          60,
          color: Tokens.heroAccent,
          textKey: const Key('best-set'),
        ),
        const SizedBox(height: 14),
        Text(
          'Top set weight (kg)',
          style: TextStyle(
            color: Tokens.onHero,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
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
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Only one session in this range. '
              'The line starts with the second.',
              key: const Key('one-session-hint'),
              style: TextStyle(color: Tokens.onHero, fontSize: 14),
            ),
          ),
      ],
    );
  }

  /// Next target, estimated 1RM and volume.
  List<Widget> _numbers(
    List<ExerciseSession> inRange,
    List<SetLog> last,
    Target target,
    AppPrefs prefs,
    double step,
    bool bw,
  ) {
    final sets = [for (final s in inRange) ...s.sets];
    final oneRm = bestOneRepMax(sets);
    // Heavier than last time: the top of the range was reached. The reps
    // cannot say so, as the lowest and top reps may be the same.
    final hitTop = last.every((s) => s.weightKg < target.weightKg);
    final lastWeight = hitTop ? target.weightKg - step : target.weightKg;
    String reps(int n) => '$n ${n == 1 ? 'rep' : 'reps'}';
    return [
      SheetRow(
        'Next target',
        hitTop
            ? 'You hit ${prefs.sets} × ${prefs.repsHigh} at '
                  '${fmtLoad(lastWeight, bodyweight: bw)}. '
                  'Add ${fmtKg(step)} kg and restart at ${reps(prefs.repsLow)}.'
            : 'Keep ${fmtLoad(lastWeight, bodyweight: bw)} and aim for '
                  '${reps(prefs.repsHigh)} on every set.',
        value: fmtSet(SetLog(target.weightKg, target.reps), bodyweight: bw),
        first: true,
      ),
      SheetRow(
        'Estimated 1RM',
        'Best single, calculated',
        // Bodyweight sets store only the added weight, so a 1RM from them
        // would be far too low.
        value: bw || oneRm <= 0 ? '—' : '${fmtKg((oneRm * 2).round() / 2)} kg',
      ),
      SheetRow(
        'Volume',
        'In this range',
        value: '${fmtThousands(volumeKg(sets))} kg',
      ),
    ];
  }

  /// Every session of the exercise, newest first, whatever range is chosen.
  List<Widget> _history(List<ExerciseSession> all, DateTime today, bool bw) {
    // "Fri 11 Dec", with the year when it is not this one.
    String date(DateTime d) =>
        d.year == today.year ? fmtDayDate(d) : '${fmtDayDate(d)} ${d.year}';
    return [
      Padding(
        key: const Key('history-card'),
        padding: const EdgeInsets.only(top: 22),
        child: SectionHead(
          'Past sessions',
          trailing: Text('kg × reps', style: _ProgressViewState._count),
        ),
      ),
      for (final s in all.reversed)
        SheetRow(
          date(s.date),
          '',
          captionWidget: SetTokens(s.sets, bodyweight: bw),
          // The session's volume; none for bodyweight alone.
          value: volumeKg(s.sets) > 0 ? fmtThousands(volumeKg(s.sets)) : null,
        ),
    ];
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

class _WeeklyCardState extends State<_WeeklyCard>
    with AutomaticKeepAliveClientMixin {
  static const _chartHeight = 150.0;

  _Metric _metric = _Metric.volume;

  /// Null is the current week, or for 1W the whole week's total.
  int? _selected;

  // The choice stays when the card scrolls far out of sight.
  @override
  bool get wantKeepAlive => true;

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
    super.build(context);
    final totals = _daily
        ? dailyTotals(widget.sessions, widget.today)
        : weeklyTotals(widget.sessions, widget.today, (widget.days / 7).ceil());
    // The bar for today (1W) or for this week.
    final last = _daily ? widget.today.weekday - 1 : totals.length - 1;
    final sel = _selected ?? last;
    final values = [for (final t in totals) _value(t)];
    final top = _top(values.reduce((a, b) => a > b ? a : b));
    final chosen = totals[sel];
    // 1W with no bar chosen reads the whole week.
    final wholeWeek = _daily && _selected == null;
    final sessions = totals.fold(0, (a, t) => a + t.sessions);
    final readout = wholeWeek
        ? values.fold<num>(0, (a, b) => a + b)
        : values[sel];

    final String when;
    if (wholeWeek) {
      when = 'This week, ${sessions == 1 ? '1 session' : '$sessions sessions'}';
    } else if (_daily) {
      when = sel == last
          ? '${fmtDayDate(chosen.start)} (today)'
          : fmtDayDate(chosen.start);
    } else {
      when =
          'Week of ${_dayText(chosen.start)}${sel == last ? ', so far' : ''}';
    }

    return KeyedSubtree(
      key: const Key('weekly-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHead(
            _daily ? 'This week, day by day' : 'Per week, Mon to Sun',
          ),
          const SizedBox(height: 4),
          Segments<_Metric>(
            values: _Metric.values,
            selected: _metric,
            label: (m) => '${m.name[0].toUpperCase()}${m.name.substring(1)}',
            keyOf: (m) => Key('metric-${m.name}'),
            onSelect: (m) => setState(() => _metric = m),
          ),
          const SizedBox(height: 14),
          Text(
            _fmt(readout),
            key: const Key('weekly-readout'),
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
          ),
          Text(
            when,
            key: const Key('weekly-when'),
            style: TextStyle(fontSize: 14, color: Tokens.muted),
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
                      color: Tokens.line,
                      alignment: Alignment.topLeft,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        maxHeight: 20,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            label,
                            style: TextStyle(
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
                              // 1W: the chosen day again is the total.
                              onTap: () => setState(
                                () => _selected = _daily && _selected == i
                                    ? null
                                    : i,
                              ),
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
                                          ? Tokens.line
                                          : i == sel || wholeWeek
                                          ? Tokens.accent
                                          : Tokens.accent.withValues(
                                              alpha: i == last ? 0.3 : 0.62,
                                            ),
                                      border: i == last && values[i] > 0
                                          ? Border.all(
                                              color: Tokens.accent,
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
                  _daily ? 'Mon' : _dayText(totals.first.start),
                  style: TextStyle(fontSize: 11, color: Tokens.muted),
                ),
                Text(
                  _daily ? 'Sun' : 'This week',
                  style: TextStyle(fontSize: 11, color: Tokens.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(height: 1, color: Tokens.line),
          const SizedBox(height: 12),
          Text(
            _summary(totals, values),
            key: const Key('weekly-summary'),
            style: TextStyle(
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
          sessions == 1
              ? '1 session this week.'
              : '$sessions sessions this week.',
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
    final text =
        'This week so far ${_fmt(cur)}. Last week ${_fmt(prev)} in total.';
    return done.isEmpty
        ? text
        : '$text Average of the weeks you trained: ${_fmt(avg.round())}.';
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

  /// Whole calendar days after the first session. In UTC, so that a clock
  /// change does not shorten a day.
  int _day(DateTime d) {
    final s = sessions.first.date;
    return DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(s.year, s.month, s.day)).inDays;
  }

  String _dateText(int day) {
    final s = sessions.first.date;
    final d = DateTime(s.year, s.month, s.day + day);
    return '${d.day} ${months[d.month - 1]}';
  }

  /// How wide the date under [day] is drawn.
  double _dateWidth(BuildContext context, int day, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: _dateText(day),
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final days = [for (final s in sessions) _day(s.date)];
    final spots = [
      for (var i = 0; i < sessions.length; i++)
        FlSpot(days[i].toDouble(), bestSet(sessions[i].sets)!.weightKg),
    ];
    final now = math.max(_day(today).toDouble(), spots.last.x);
    // The next session sits a little after today.
    final gap = math.max(1.0, now * 0.06);
    final next = FlSpot(now + gap, target.weightKg);
    final weights = [...spots.map((s) => s.y), next.y];
    final axis = weightAxis(weights.reduce(math.min), weights.reduce(math.max));

    final label = TextStyle(color: Tokens.onHero, fontSize: 11);
    final minX = -gap / 2;
    final maxX = next.x + gap / 2;
    // Grows with the text, so a number never wraps.
    final leftSize = MediaQuery.textScalerOf(context).scale(11) * 3.6;
    final widths = {for (final d in days) d: _dateWidth(context, d, label)};
    final labelWidth = widths.values.reduce(math.max);

    Widget chart(List<int> dated, double Function(int) shift) => LineChart(
      LineChartData(
        minX: minX,
        maxX: maxX,
        minY: axis.min,
        maxY: axis.max,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: axis.step,
          getDrawingHorizontalLine: (_) => FlLine(
            color: Tokens.onHero.withValues(alpha: 0.2),
            strokeWidth: 1,
          ),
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
              interval: 1,
              minIncluded: false,
              maxIncluded: false,
              getTitlesWidget: (v, meta) => dated.contains(v)
                  ? SideTitleWidget(
                      meta: meta,
                      child: Transform.translate(
                        offset: Offset(shift(v.round()), 0),
                        child: Text(_dateText(v.round()), style: label),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: leftSize,
              interval: axis.step,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                child: Text(fmtKg(v), style: label),
              ),
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: Tokens.heroAccent,
            barWidth: 4,
            dotData: const FlDotData(),
          ),
          // The next target: dashed, to a hollow dot.
          LineChartBarData(
            spots: [spots.last, next],
            color: Tokens.heroAccent,
            barWidth: 2,
            dashArray: [6, 5],
            dotData: FlDotData(
              checkToShowDot: (s, _) => s == next,
              getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                radius: 5,
                color: Tokens.hero,
                strokeWidth: 3,
                strokeColor: Tokens.heroAccent,
              ),
            ),
          ),
        ],
      ),
    );

    // Which dates fit depends on how wide a day is drawn.
    return LayoutBuilder(
      builder: (context, constraints) {
        final dayWidth = (constraints.maxWidth - leftSize) / (maxX - minX);
        // A date is centred on its point. The card reaches Tokens.side past
        // the chart; one that would pass that edge moves left to end on it.
        double shift(int day) => math.min(
          0,
          constraints.maxWidth +
              Tokens.side -
              (leftSize + (day - minX) * dayWidth + widths[day]! / 2),
        );
        final dated = chartDateDays(days, minGap: (labelWidth + 6) / dayWidth);
        // A moved last date must not run into the one before it.
        dated.removeWhere(
          (d) =>
              d != days.last &&
              (days.last - d) * dayWidth < labelWidth + 6 - shift(days.last),
        );
        return chart(dated, shift);
      },
    );
  }
}
