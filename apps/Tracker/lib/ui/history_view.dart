import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/plan_tabs.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../logic/volume_change.dart';
import '../logic/week_total.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'compare_screen.dart';
import 'edit_session_screen.dart';
import 'first_workout_button.dart';
import 'widgets/display.dart';
import 'widgets/empty_page.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/plan_tabs_row.dart';
import 'widgets/set_tokens.dart';
import 'widgets/swipe_tabs.dart';

List<SetLog> _logs(LoggedExercise e) => [
  for (final s in e.sets) SetLog(s.weightKg, s.reps),
];

List<SetLog> _allLogs(WorkoutDetail w) => [
  for (final e in w.exercises) ..._logs(e),
];

double _volume(WorkoutDetail w) => volumeKg(_allLogs(w));

/// How many exercises a session shows before "more exercises".
const _shownExercises = 2;

class HistoryView extends ConsumerStatefulWidget {
  const HistoryView({super.key});

  @override
  ConsumerState<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends ConsumerState<HistoryView> {
  int? _planId; // null = Weekly

  /// The ticked sessions while two are being picked, null otherwise.
  List<WorkoutDetail>? _picked;

  /// The Monday of the ticked week. Weeks are picked instead of sessions, so
  /// [_picked] is empty while this is set.
  DateTime? _pickedWeek;

  /// The sessions opened to show every exercise.
  final Set<int> _expanded = {};

  bool _isPicked(WorkoutDetail w) =>
      _picked?.any((p) => p.workout.id == w.workout.id) ?? false;

  /// Ticks or unticks [w]. The second tick opens the comparison.
  void _tick(WorkoutDetail w) {
    final picked = _picked;
    if (picked == null || _pickedWeek != null) return;
    if (_isPicked(w)) {
      setState(() => _picked = const []);
      return;
    }
    if (picked.isEmpty) {
      setState(() => _picked = [w]);
      return;
    }
    _compare(picked.first, w);
  }

  void _compare(WorkoutDetail first, WorkoutDetail second) {
    setState(() => _picked = null);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CompareScreen(
          first: first,
          second: second,
          now: ref.read(clockProvider)(),
        ),
      ),
    );
  }

  /// Ticks or unticks the week of [week]. The second tick opens the
  /// comparison. [all] is every session.
  void _tickWeek(DateTime week, List<WorkoutDetail> all) {
    final picked = _pickedWeek;
    if (picked == null) {
      setState(() => _pickedWeek = week);
    } else if (picked == week) {
      setState(() => _pickedWeek = null);
    } else {
      _compareWeeks(all, picked, week);
    }
  }

  void _compareWeeks(List<WorkoutDetail> all, DateTime first, DateTime second) {
    _stopPicking();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CompareScreen.weeks(
          sessions: all,
          firstWeek: first,
          secondWeek: second,
          now: ref.read(clockProvider)(),
        ),
      ),
    );
  }

  void _stopPicking() => setState(() {
    _picked = null;
    _pickedWeek = null;
  });

  /// Chooses a plan tab. Only Weekly picks weeks, so a ticked one is let go.
  void _select(int? planId) => setState(() {
    _planId = planId;
    if (planId != null) _pickedWeek = null;
  });

  /// A week card that can be ticked while picking.
  Widget _pickableWeek(
    DateTime week,
    List<WorkoutDetail> all,
    Widget Function(Widget tick) card,
  ) {
    final hasSets = all.any(
      (w) => weekStart(w.workout.startedAt) == week && _hasSets(w),
    );
    final enabled = hasSets && _picked!.isEmpty;
    final picked = _pickedWeek == week;
    return _Pickable(
      key: Key('pick-week-${week.toIso8601String().substring(0, 10)}'),
      picked: picked,
      onTap: enabled ? () => _tickWeek(week, all) : null,
      child: card(
        hasSets
            ? Icon(
                picked ? Icons.check_circle : Icons.circle_outlined,
                color: Tokens.heroAccent.withValues(alpha: enabled ? 1 : 0.35),
              )
            : Text('No sets', style: TextStyle(color: Tokens.onHero)),
      ),
    );
  }

  Future<void> _edit(WorkoutDetail w) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => EditSessionScreen(session: w)),
    );
    ref.invalidate(historyProvider);
    ref.invalidate(todayStatsProvider);
  }

  Future<void> _delete(WorkoutDetail w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text(
          'Its sets are removed from your history and progress.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Delete session'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final db = await ref.read(databaseProvider.future);
    await db.deleteWorkout(w.workout.id);
    ref.invalidate(historyProvider);
  }

  /// The title, the Compare button when [canPick], and the plan tabs.
  Widget _top({
    required bool canPick,
    List<PlanTab> tabs = const [],
    int? selected,
  }) => PageColumn(
    children: [
      // The button drops below the title when both do not fit on one line.
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          const Display('History', 44),
          if (canPick)
            TextButton.icon(
              key: const Key('compare-start'),
              onPressed: () => setState(() {
                _picked = const [];
                _pickedWeek = null;
              }),
              style: TextButton.styleFrom(
                backgroundColor: Tokens.control,
                foregroundColor: Tokens.text,
                minimumSize: const Size(44, 44),
              ),
              icon: const Icon(Icons.compare_arrows, size: 20),
              label: const Text('Compare'),
            ),
        ],
      ),
      if (PlanTabsRow.shows(tabs)) ...[
        const SizedBox(height: 12),
        PlanTabsRow(
          tabs,
          selected: selected,
          allLabel: 'Weekly',
          onSelect: _select,
        ),
      ],
    ],
  );

  /// The kg moved this week by the sessions the filter keeps. [rows] lists
  /// this week's workouts under it.
  Widget _hero(
    List<WorkoutDetail> shown,
    DateTime now, {
    bool rows = false,
    Widget? tick,
  }) {
    final sessions = [
      for (final w in shown) (start: w.workout.startedAt, sets: _allLogs(w)),
    ];
    final week = weekTotal(sessions, now);
    final last = weekTotal(
      sessions,
      DateTime(now.year, now.month, now.day - 7),
    ).volumeKg;
    return _WeekTotal(
      caption: 'Kg moved this week',
      sessions: week.sessions,
      volumeKg: week.volumeKg,
      previousKg: last,
      numberKey: const Key('week-total'),
      tick: tick,
      workouts: [
        if (rows)
          for (final w in shown)
            if (weekStart(w.workout.startedAt) == weekStart(now)) w,
      ],
      note: Text(
        '${last > 0 ? (week.volumeKg / last * 100).round() : 0}% of last '
        'week\'s ${fmtThousands(last)} kg',
        key: const Key('week-ratio'),
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Tokens.onHero,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(historyProvider);
    final now = ref.watch(clockProvider)();
    return async.when(
      loading: () => PanelPage(top: _top(canPick: false), sheet: const []),
      error: (e, _) => PanelPage(
        top: _top(canPick: false),
        sheet: [_Empty('Could not load history: $e')],
      ),
      data: (all) {
        if (all.isEmpty) {
          return const EmptyPage(
            key: Key('history-empty'),
            top: Display('History', 44),
            art: Column(
              children: [
                _GhostRow(170),
                SizedBox(height: 10),
                _GhostRow(130),
                SizedBox(height: 10),
                _GhostRow(150),
              ],
            ),
            title: 'Nothing logged yet',
            text: 'Finish a workout and it shows here, week by week.',
            actions: [FirstWorkoutButton()],
          );
        }
        final tabs = ref.watch(planTabsProvider).value ?? const <PlanTab>[];
        // Null when Weekly is chosen, or the chosen plan is gone.
        final tab = tabs.where((t) => t.planId == _planId).firstOrNull;
        final shown = [
          for (final w in all)
            if (tab == null || w.workout.planId == tab.planId) w,
        ];
        final canPick = all.where(_hasSets).length >= 2;
        final picked = _picked;
        // Newest first, so these are the two latest of the chosen plan.
        final latest = tab == null
            ? const <WorkoutDetail>[]
            : shown.where(_hasSets).take(2).toList();
        // A week with nothing in it gets one line, not a card of zeros.
        final empty = !shown.any(
          (w) => weekStart(w.workout.startedAt) == weekStart(now),
        );
        // Newest first: the weeks that have something to compare.
        final weeks = {
          for (final w in all)
            if (_hasSets(w)) weekStart(w.workout.startedAt),
        }.take(2).toList();
        // Above the list, so it stays in view while scrolling.
        final page = Column(
          children: [
            if (picked != null)
              _PickBar(
                count: picked.length + (_pickedWeek == null ? 0 : 1),
                // Weekly picks weeks too.
                prompt: tab == null ? 'Pick two' : 'Pick two sessions',
                latestLabel: tab == null
                    ? (weeks.length < 2 ? null : 'Last 2 weeks')
                    // No plan name: the chosen tab says it, and a long one
                    // would push the buttons onto their own line.
                    : (latest.length < 2 ? null : 'Last 2'),
                onLatest: () => tab == null
                    ? _compareWeeks(all, weeks[0], weeks[1])
                    : _compare(latest[0], latest[1]),
                onCancel: _stopPicking,
              ),
            Expanded(
              child: PanelPage(
                // The pick bar covers the status bar while it shows.
                padStatusBar: picked == null,
                top: _top(
                  canPick: canPick && picked == null,
                  tabs: tabs,
                  selected: tab?.planId,
                ),
                hero: empty
                    ? null
                    : picked != null && tab == null
                    // This week has no card below, so the hero is ticked.
                    ? _pickableWeek(
                        weekStart(now),
                        all,
                        (tick) => _hero(shown, now, rows: true, tick: tick),
                      )
                    : _hero(shown, now, rows: tab == null),
                sheet: [
                  if (shown.isEmpty)
                    const _Empty('No sessions here')
                  else ...[
                    if (empty)
                      Padding(
                        key: const Key('week-none'),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Text(
                          'No sessions this week',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Tokens.muted),
                        ),
                      ),
                    ..._weeks(shown, now, rows: tab == null),
                  ],
                ],
              ),
            ),
          ],
        );
        return SwipeTabs(
          tabs,
          selected: tab?.planId,
          onSelect: _select,
          child: page,
        );
      },
    );
  }

  /// A past week's card: the hero's, against the week before it.
  Widget _pastWeek(
    String label,
    int sessions,
    double volumeKg,
    double previousKg,
    List<WorkoutDetail> workouts, {
    Widget? tick,
  }) {
    final p = volumeChange(previousKg, volumeKg).percent;
    return _WeekTotal(
      tick: tick,
      caption: label,
      sessions: sessions,
      volumeKg: volumeKg,
      previousKg: previousKg,
      workouts: workouts,
      note: p == null
          ? null
          : Text(
              p == 0
                  ? 'Same as the week before'
                  : '${fmtSigned(p)}% on the week before',
              // Large and bold, so the loss colour reads on the card.
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: p > 0
                    ? Tokens.heroAccent
                    : p < 0
                    ? Tokens.onCard(Tokens.down)
                    : Tokens.onHero,
              ),
            ),
    );
  }

  /// [rows] lists each past week's workouts on its card.
  List<Widget> _weeks(
    List<WorkoutDetail> sessions,
    DateTime now, {
    required bool rows,
  }) {
    final weeks = <DateTime, List<WorkoutDetail>>{};
    for (final w in sessions) {
      weeks.putIfAbsent(weekStart(w.workout.startedAt), () => []).add(w);
    }
    final thisWeek = weekStart(now);
    final volumes = {
      for (final e in weeks.entries)
        e.key: e.value.fold(0.0, (s, w) => s + _volume(w)),
    };
    Widget card(DateTime week, List<WorkoutDetail> inWeek, [Widget? tick]) =>
        _pastWeek(
          weekName(week, now),
          inWeek.length,
          volumes[week]!,
          volumes[DateTime(week.year, week.month, week.day - 7)] ?? 0,
          rows ? inWeek : const [],
          tick: tick,
        );
    return [
      for (final e in weeks.entries) ...[
        // This week's total is the hero, so it has no card.
        if (e.key != thisWeek)
          FullBleed(
            child: _picked != null && rows
                ? _pickableWeek(
                    e.key,
                    sessions,
                    (tick) => card(e.key, e.value, tick),
                  )
                : card(e.key, e.value),
          ),
        for (final (i, w) in e.value.indexed)
          _picked == null
              ? _SessionRow(
                  session: w,
                  first: i == 0,
                  expanded: _expanded.contains(w.workout.id),
                  onExpand: () => setState(() => _expanded.add(w.workout.id)),
                  onDelete: () => _delete(w),
                  onEdit: () => _edit(w),
                )
              : _Pickable(
                  key: Key('pick-session-${w.workout.id}'),
                  picked: _isPicked(w),
                  onTap: _hasSets(w) && _pickedWeek == null
                      ? () => _tick(w)
                      : null,
                  child: _SessionRow(
                    session: w,
                    first: i == 0,
                    expanded: true,
                    trailing: _hasSets(w)
                        ? Icon(
                            _isPicked(w)
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            color: _isPicked(w)
                                ? Tokens.accent
                                // Faded while a week is picked.
                                : Tokens.muted.withValues(
                                    alpha: _pickedWeek == null ? 1 : 0.35,
                                  ),
                          )
                        : Text(
                            'No sets',
                            style: TextStyle(color: Tokens.muted),
                          ),
                  ),
                ),
      ],
    ];
  }
}

bool _hasSets(WorkoutDetail w) => canCompare(toCompareSession(w));

/// The outline of a session that is not there yet.
class _GhostRow extends StatelessWidget {
  const _GhostRow(this.line);

  /// How long the line that stands for its name is.
  final double line;

  @override
  Widget build(BuildContext context) => Dashed(
    height: 56,
    radius: 16,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Tokens.control,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: line,
            height: 10,
            decoration: BoxDecoration(
              color: Tokens.control,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
        ],
      ),
    ),
  );
}

/// What a week card holds: its name, sessions and kg moved, then a bar of the
/// kg towards [previousKg] with [note] under it, then a row per workout.
class _WeekTotal extends StatelessWidget {
  const _WeekTotal({
    required this.caption,
    required this.sessions,
    required this.volumeKg,
    required this.previousKg,
    this.note,
    this.numberKey,
    this.workouts = const [],
    this.tick,
  });

  final String caption;
  final int sessions;
  final double volumeKg;

  /// Zero leaves out the bar and the note.
  final double previousKg;
  final Widget? note;
  final Key? numberKey;

  /// Newest first. Empty leaves out the rows.
  final List<WorkoutDetail> workouts;

  /// The mark shown while weeks are being picked.
  final Widget? tick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: HeroCaption(
              caption,
              sessions == 1 ? '1 session' : '$sessions sessions',
            ),
          ),
          if (tick != null) ...[const SizedBox(width: 12), tick!],
        ],
      ),
      Display(
        fmtThousands(volumeKg),
        98,
        color: Tokens.heroAccent,
        textKey: numberKey,
      ),
      if (previousKg > 0) ...[
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (volumeKg / previousKg).clamp(0.0, 1.0),
            minHeight: 12,
            color: Tokens.heroAccent,
            backgroundColor: Tokens.heroAccent.withValues(alpha: 0.2),
          ),
        ),
        const SizedBox(height: 8),
        ?note,
      ],
      if (workouts.isNotEmpty) ...[
        const SizedBox(height: 12),
        _WeekRows(workouts),
      ],
    ],
  );
}

/// A week's workouts. More than [_shown] scroll inside a box, so the card
/// stays short.
class _WeekRows extends StatefulWidget {
  const _WeekRows(this.workouts);

  final List<WorkoutDetail> workouts;

  @override
  State<_WeekRows> createState() => _WeekRowsState();
}

class _WeekRowsState extends State<_WeekRows> {
  static const _shown = 2;
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Two lines of text and the space around them.
    final height = 16 + (scaler.scale(16) + scaler.scale(14)) * 1.3;
    const top = TextStyle(fontSize: 16, height: 1.3);
    const under = TextStyle(fontSize: 14, height: 1.3);
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final w in widget.workouts)
          SizedBox(
            key: Key('week-row-${w.workout.id}'),
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // One line, so every row is as tall as the box counts on. The
                // entry below has the whole name.
                Text(
                  w.planName ?? 'Workout',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: top.copyWith(fontWeight: FontWeight.w700),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      fmtDayDate(w.workout.startedAt).split(' ').first,
                      style: under,
                    ),
                    const SizedBox(width: 8),
                    // Very large text shrinks the kg, so it stays on the line.
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${fmtThousands(_volume(w))} kg',
                          style: under.copyWith(
                            color: Tokens.heroAccent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
    if (widget.workouts.length <= _shown) return rows;
    return SizedBox(
      key: const Key('week-rows-scroll'),
      // Half of the next row shows, so it reads as a list to scroll.
      height: height * (_shown + 0.5),
      child: RawScrollbar(
        controller: _controller,
        thumbVisibility: true,
        // The safe areas are the screen's, not this box's.
        padding: EdgeInsets.zero,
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

/// [prompt] with a way out, and a shortcut to the latest two.
class _PickBar extends StatelessWidget {
  const _PickBar({
    required this.count,
    required this.prompt,
    required this.latestLabel,
    required this.onLatest,
    required this.onCancel,
  });

  final int count;

  /// Shown until something is ticked.
  final String prompt;

  /// Null when there are no two sessions or weeks to offer.
  final String? latestLabel;
  final VoidCallback onLatest;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Tokens.top,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.side, 4, 12, 4),
        child: SizedBox(
          width: double.infinity,
          // The buttons drop below the text when they do not fit next to it.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                count == 0 ? prompt : '$count of 2 picked',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Wrap(
                children: [
                  if (latestLabel != null && count == 0)
                    TextButton(
                      key: const Key('compare-latest'),
                      onPressed: onLatest,
                      child: Text(latestLabel!),
                    ),
                  TextButton(
                    key: const Key('compare-cancel'),
                    onPressed: onCancel,
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A session row that can be ticked. [onTap] is null when it cannot be.
class _Pickable extends StatelessWidget {
  const _Pickable({
    super.key,
    required this.picked,
    required this.onTap,
    required this.child,
  });

  final bool picked;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      checked: onTap == null ? null : picked,
      enabled: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: child,
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 40),
    child: Center(
      child: Text(text, style: TextStyle(color: Tokens.muted)),
    ),
  );
}

/// One session: name, volume, date, and every exercise with its sets.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.session,
    required this.first,
    required this.expanded,
    this.onExpand,
    this.onDelete,
    this.onEdit,
    this.trailing,
  });

  final WorkoutDetail session;

  /// The first session of a week has no line above it.
  final bool first;

  /// Every exercise shows, not only the first two.
  final bool expanded;
  final VoidCallback? onExpand;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;

  /// Shown in place of the menu while sessions are being picked.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final w = session.workout;
    final name = session.planName ?? 'Workout';
    final end = w.endedAt;
    final minutes = end == null
        ? null
        : sessionMinutes(w.startedAt, end, [
            for (final e in session.exercises)
              for (final s in e.sets) s.createdAt,
          ]);
    final when = minutes == null
        ? fmtDayDate(w.startedAt)
        : '${fmtDayDate(w.startedAt)} · $minutes min';
    final all = session.exercises;
    final shown = expanded ? all.length : _shownExercises;
    final hidden = all.length - shown;
    return Container(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      decoration: BoxDecoration(
        border: Border(
          top: first
              ? BorderSide.none
              : BorderSide(color: Tokens.line, width: 1.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // A long name or large text moves the volume below.
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.95,
                          ),
                        ),
                        Text(
                          '${fmtThousands(_volume(session))} kg',
                          style: TextStyle(
                            color: Tokens.accent,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      when,
                      style: TextStyle(
                        color: Tokens.muted,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null)
                Padding(
                  padding: const EdgeInsets.only(left: 12, top: 6),
                  child: trailing,
                )
              else
                PopupMenuButton<String>(
                  tooltip: 'Options for $name session',
                  icon: Icon(Icons.more_horiz, color: Tokens.muted),
                  padding: EdgeInsets.zero,
                  onSelected: (v) => switch (v) {
                    'edit' => onEdit?.call(),
                    _ => onDelete?.call(),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit session')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete session'),
                    ),
                  ],
                ),
            ],
          ),
          for (final e in all.take(shown))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The name wraps; it is never cut off.
                  Text(
                    e.exercise.name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SetTokens(
                    _logs(e),
                    bodyweight: e.exercise.equipment == 'Bodyweight',
                  ),
                ],
              ),
            ),
          if (hidden > 0)
            TextButton(
              key: Key('more-exercises-${w.id}'),
              onPressed: onExpand,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                alignment: Alignment.centerLeft,
              ),
              child: Text(
                hidden == 1 ? '1 more exercise' : '$hidden more exercises',
              ),
            ),
        ],
      ),
    );
  }
}
