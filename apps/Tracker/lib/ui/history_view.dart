import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/plan_tabs.dart';
import '../logic/session_change.dart';
import '../logic/stats.dart';
import '../logic/week_total.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'compare_screen.dart';
import 'first_workout_button.dart';
import 'session_screen.dart';
import 'widgets/display.dart';
import 'widgets/empty_page.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/plan_tabs_row.dart';
import 'widgets/sheen.dart';
import 'widgets/swipe_tabs.dart';
import 'widgets/week_bars.dart';

const _fullDays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// How many exercises a row names before "N more".
const _named = 2;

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
          sessions: ref.read(historyProvider).value ?? const [],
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
    Color tickColor,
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
                color: tickColor.withValues(alpha: enabled ? 1 : 0.35),
              )
            : Text('No sets', style: TextStyle(color: tickColor)),
      ),
    );
  }

  /// The title, the Compare button when [canPick], and the plan tabs.
  Widget _top({
    required bool canPick,
    List<PlanTab> tabs = const [],
    int? selected,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 18),
    child: PageColumn(
      children: [
        // The button drops below the title when both do not fit on one line.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            const Display('History', 40),
            if (canPick)
              TextButton(
                key: const Key('compare-start'),
                onPressed: () => setState(() {
                  _picked = const [];
                  _pickedWeek = null;
                }),
                style: Sheen.onButton(
                  TextButton.styleFrom(
                    backgroundColor: Tokens.control,
                    foregroundColor: Tokens.text,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: const StadiumBorder(),
                  ),
                  Tokens.control,
                  Tokens.pill,
                ),
                child: const Text('Compare'),
              ),
          ],
        ),
        if (PlanTabsRow.shows(tabs)) ...[
          const SizedBox(height: 16),
          PlanTabsRow(
            tabs,
            selected: selected,
            allLabel: 'Weekly',
            glossy: true,
            onSelect: _select,
          ),
        ],
      ],
    ),
  );

  /// The kg moved this week by the sessions the filter keeps, a day at a time
  /// against last week.
  Widget _weekCard(List<WorkoutDetail> shown, DateTime now, [Widget? tick]) {
    final sessions = [
      for (final w in shown)
        (
          start: w.workout.startedAt,
          sets: [
            for (final e in toCompareSession(w).exercises) ...e.sets,
          ],
        ),
    ];
    final week = weekTotal(sessions, now);
    final days = weekByDay(sessions, now);
    final ahead = days.ahead.round();
    final day = _fullDays[now.weekday - 1];
    return Sheen(
      key: const Key('week-card'),
      color: Tokens.hero,
      radius: Tokens.panelRadius,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.side, 22, Tokens.side, 22),
        child: OnHero(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: HeroCaption(
                      'This week so far',
                      week.sessions == 1
                          ? '1 session'
                          : '${week.sessions} sessions',
                    ),
                  ),
                  if (tick != null) ...[const SizedBox(width: 12), tick],
                ],
              ),
              Display(
                '${fmtThousands(week.volumeKg)} kg',
                58,
                color: Tokens.heroAccent,
                textKey: const Key('week-total'),
              ),
              if (days.hasLast) ...[
                const SizedBox(height: 4),
                Text(
                  ahead == 0
                      ? 'Level with last $day'
                      : '${fmtThousands(ahead.abs().toDouble())} kg '
                            '${ahead > 0 ? 'ahead of' : 'behind'} last $day',
                  key: const Key('week-ahead'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              WeekBars(days.days, hasLast: days.hasLast),
            ],
          ),
        ),
      ),
    );
  }

  /// The page without sessions: its header and whatever [below] says.
  Widget _bare(List<Widget> below) => SafeArea(
    bottom: false,
    child: ListView(children: [_top(canPick: false), ...below]),
  );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(historyProvider);
    final now = ref.watch(clockProvider)();
    return async.when(
      loading: () => _bare(const []),
      error: (e, _) => _bare([_Empty('Could not load history: $e')]),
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
        final items = [
          _top(
            canPick: canPick && picked == null,
            tabs: tabs,
            selected: tab?.planId,
          ),
          if (shown.isEmpty)
            const _Empty('No sessions here')
          else ...[
            if (!empty)
              picked != null && tab == null
                  // This week has no box below, so the card is ticked.
                  ? _pickableWeek(
                      weekStart(now),
                      all,
                      Tokens.heroAccent,
                      (tick) => _weekCard(shown, now, tick),
                    )
                  : _weekCard(shown, now)
            else
              Padding(
                key: const Key('week-none'),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'No sessions this week',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Tokens.muted),
                ),
              ),
            const SizedBox(height: 12),
            ..._weeks(shown, now, weekly: tab == null),
          ],
        ];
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
              child: SafeArea(
                // The pick bar covers the status bar while it shows.
                top: picked == null,
                bottom: false,
                child: ListView.builder(
                  // Clears the floating tab bar.
                  padding: const EdgeInsets.only(bottom: 120),
                  itemCount: items.length,
                  itemBuilder: (_, i) => items[i],
                ),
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

  /// The sessions, each week before this one under a box with its total.
  /// [weekly] lets those boxes be ticked while picking.
  List<Widget> _weeks(
    List<WorkoutDetail> sessions,
    DateTime now, {
    required bool weekly,
  }) {
    final weeks = <DateTime, List<WorkoutDetail>>{};
    for (final w in sessions) {
      weeks.putIfAbsent(weekStart(w.workout.startedAt), () => []).add(w);
    }
    final thisWeek = weekStart(now);
    Widget box(DateTime week, List<WorkoutDetail> inWeek, [Widget? tick]) =>
        _WeekBox(
          weekName(week, now),
          sessions: inWeek.length,
          kg: inWeek.fold(0.0, (s, w) => s + sessionKg(w)),
          tick: tick,
        );
    return [
      for (final e in weeks.entries) ...[
        // This week's total is the card above, so it has no box.
        if (e.key != thisWeek)
          _picked != null && weekly
              ? _pickableWeek(
                  e.key,
                  sessions,
                  Tokens.accent,
                  (tick) => box(e.key, e.value, tick),
                )
              : box(e.key, e.value),
        for (final (i, w) in e.value.indexed)
          _picked == null
              ? _SessionRow(
                  key: Key('session-row-${w.workout.id}'),
                  session: w,
                  first: i == 0,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SessionScreen(sessionId: w.workout.id),
                    ),
                  ),
                  trailing: SessionMenu(
                    name: w.planName ?? 'Workout',
                    onEdit: () => editSession(context, ref, w),
                    onDelete: () => deleteSession(context, ref, w),
                  ),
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
                    trailing: Padding(
                      padding: const EdgeInsets.only(left: 12, top: 4),
                      child: _hasSets(w)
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

/// A past week: its name, kg moved and number of sessions.
class _WeekBox extends StatelessWidget {
  const _WeekBox(
    this.name, {
    required this.sessions,
    required this.kg,
    this.tick,
  });

  final String name;
  final int sessions;
  final double kg;

  /// The mark shown while weeks are being picked.
  final Widget? tick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Tokens.side, 14, Tokens.side, 6),
    child: Sheen(
      color: Tokens.control,
      radius: 20,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          children: [
            Expanded(
              // The total drops below the name when both do not fit.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${fmtThousands(kg)} kg · '
                    '${sessions == 1 ? '1 session' : '$sessions sessions'}',
                    style: const TextStyle(fontSize: 15),
                  ),
                ],
              ),
            ),
            if (tick != null) ...[const SizedBox(width: 12), tick!],
          ],
        ),
      ),
    ),
  );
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

/// One session: name, then kg, date and length, then the first exercises.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    super.key,
    required this.session,
    required this.first,
    required this.trailing,
    this.onTap,
  });

  final WorkoutDetail session;

  /// The first session of a week has no line above it.
  final bool first;

  /// The menu, or the tick while sessions are being picked.
  final Widget trailing;

  /// Null while picking, when the tick takes the taps.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final minutes = minutesOf(session);
    final date = fmtDayDate(session.workout.startedAt);
    final names = [for (final e in session.exercises) e.exercise.name];
    final more = names.length - _named;
    final muted = TextStyle(color: Tokens.muted, fontSize: 15);
    final row = Container(
      margin: const EdgeInsets.symmetric(horizontal: Tokens.side),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          top: first
              ? BorderSide.none
              : BorderSide(color: Tokens.line, width: 1.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.planName ?? 'Workout',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${fmtThousands(sessionKg(session))} kg',
                        style: TextStyle(
                          color: Tokens.accent,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      TextSpan(
                        text: minutes == null
                            ? ' · $date'
                            : ' · $date · $minutes min',
                      ),
                    ],
                  ),
                  style: muted,
                ),
                if (names.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    [
                      ...names.take(_named),
                      if (more > 0) '$more more',
                    ].join(', '),
                    style: muted.copyWith(fontSize: 14),
                  ),
                ],
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}
