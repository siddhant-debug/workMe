import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/exercise_catalogue.dart';
import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../logic/volume_change.dart';
import '../logic/week_total.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'compare_screen.dart';
import 'edit_session_screen.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/section_head.dart';
import 'widgets/segments.dart';
import 'widgets/set_tokens.dart';

List<SetLog> _logs(LoggedExercise e) => [
  for (final s in e.sets) SetLog(s.weightKg, s.reps),
];

List<SetLog> _allLogs(WorkoutDetail w) => [
  for (final e in w.exercises) ..._logs(e),
];

double _volume(WorkoutDetail w) => volumeKg(_allLogs(w));

/// The kind of session: the category with the most sets.
ExerciseCategory? _kind(WorkoutDetail w) {
  final counts = <String, int>{};
  for (final e in w.exercises) {
    counts[e.exercise.category] =
        (counts[e.exercise.category] ?? 0) + e.sets.length;
  }
  String? best;
  for (final c in counts.entries) {
    if (best == null || c.value > counts[best]!) best = c.key;
  }
  for (final c in ExerciseCategory.values) {
    if (c.name == best) return c;
  }
  return null;
}

/// The heading of a week before this one.
String _weekLabel(DateTime week, DateTime now) {
  final thisWeek = weekStart(now);
  if (week == DateTime(thisWeek.year, thisWeek.month, thisWeek.day - 7)) {
    return 'Last week';
  }
  return 'Week of ${week.day} ${months[week.month - 1]}';
}

/// How many exercises a session shows before "more exercises".
const _shownExercises = 3;

class HistoryView extends ConsumerStatefulWidget {
  const HistoryView({super.key});

  @override
  ConsumerState<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends ConsumerState<HistoryView> {
  ExerciseCategory? _filter; // null = All

  /// The ticked sessions while two are being picked, null otherwise.
  List<WorkoutDetail>? _picked;

  /// The sessions opened to show every exercise.
  final Set<int> _expanded = {};

  bool _isPicked(WorkoutDetail w) =>
      _picked?.any((p) => p.workout.id == w.workout.id) ?? false;

  /// Ticks or unticks [w]. The second tick opens the comparison.
  void _tick(WorkoutDetail w) {
    final picked = _picked;
    if (picked == null) return;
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

  /// The title, the Compare button when [canPick], and the filter.
  Widget _top({required bool canPick}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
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
              onPressed: () => setState(() => _picked = const []),
              style: TextButton.styleFrom(
                backgroundColor: Tokens.control,
                foregroundColor: Tokens.text,
                minimumSize: const Size(44, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.compare_arrows, size: 20),
              label: const Text('Compare'),
            ),
        ],
      ),
      const SizedBox(height: 12),
      Segments<ExerciseCategory?>(
        values: const [null, ...ExerciseCategory.values],
        selected: _filter,
        label: (c) => c == null ? 'All' : _categoryName(c),
        onSelect: (c) => setState(() => _filter = c),
      ),
    ],
  );

  /// The kg moved this week by the sessions the filter keeps.
  Widget _hero(List<WorkoutDetail> shown, DateTime now) {
    final sessions = [
      for (final w in shown) (start: w.workout.startedAt, sets: _allLogs(w)),
    ];
    final week = weekTotal(sessions, now);
    final last = weekTotal(
      sessions,
      DateTime(now.year, now.month, now.day - 7),
    ).volumeKg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCaption(
          'Kg moved this week',
          week.sessions == 1 ? '1 session' : '${week.sessions} sessions',
        ),
        Display(
          fmtThousands(week.volumeKg),
          98,
          color: Tokens.accent,
          textKey: const Key('week-total'),
        ),
        if (last > 0) ...[
          const SizedBox(height: 10),
          // How far this week is towards last week.
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (week.volumeKg / last).clamp(0.0, 1.0),
              minHeight: 12,
              color: Tokens.accent,
              backgroundColor: Tokens.accent.withValues(alpha: 0.2),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${(week.volumeKg / last * 100).round()}% of last week\'s '
            '${fmtThousands(last)} kg',
            key: const Key('week-ratio'),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Tokens.text,
            ),
          ),
        ],
      ],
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
        final shown = [
          for (final w in all)
            if (_filter == null || _kind(w) == _filter) w,
        ];
        final canPick = all.where(_hasSets).length >= 2;
        final picked = _picked;
        // Newest first, so these are the two latest of the chosen kind.
        final filter = _filter;
        final latest = filter == null
            ? const <WorkoutDetail>[]
            : shown.where(_hasSets).take(2).toList();
        // Above the list, so it stays in view while scrolling.
        return Column(
          children: [
            if (picked != null)
              _PickBar(
                count: picked.length,
                latestLabel: filter == null || latest.length < 2
                    ? null
                    : 'Last 2 ${_categoryName(filter)}',
                onLatest: () => _compare(latest[0], latest[1]),
                onCancel: () => setState(() => _picked = null),
              ),
            Expanded(
              child: PanelPage(
                // The pick bar covers the status bar while it shows.
                padStatusBar: picked == null,
                top: _top(canPick: canPick && picked == null),
                hero: _hero(shown, now),
                sheet: [
                  if (all.isEmpty)
                    const _Empty('No sessions yet')
                  else if (shown.isEmpty)
                    const _Empty('No sessions here')
                  else
                    ..._weeks(shown, now),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _weeks(List<WorkoutDetail> sessions, DateTime now) {
    final weeks = <DateTime, List<WorkoutDetail>>{};
    for (final w in sessions) {
      weeks.putIfAbsent(weekStart(w.workout.startedAt), () => []).add(w);
    }
    final thisWeek = weekStart(now);
    final volumes = {
      for (final e in weeks.entries)
        e.key: e.value.fold(0.0, (s, w) => s + _volume(w)),
    };
    return [
      for (final e in weeks.entries) ...[
        // This week's total is the hero, so it has no heading.
        if (e.key != thisWeek)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: _WeekHead(
              _weekLabel(e.key, now),
              volumes[e.key]!,
              volumeChange(
                volumes[DateTime(e.key.year, e.key.month, e.key.day - 7)] ?? 0,
                volumes[e.key]!,
              ).percent,
            ),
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
                  onTap: _hasSets(w) ? () => _tick(w) : null,
                  child: _SessionRow(
                    session: w,
                    first: i == 0,
                    expanded: true,
                    trailing: _hasSets(w)
                        ? Icon(
                            _isPicked(w)
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            color: _isPicked(w) ? Tokens.accent : Tokens.muted,
                          )
                        : const Text(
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

String _categoryName(ExerciseCategory c) =>
    '${c.name[0].toUpperCase()}${c.name.substring(1)}';

/// A past week: its kg, and the change from the week before it.
class _WeekHead extends StatelessWidget {
  const _WeekHead(this.label, this.volumeKg, this.percent);

  final String label;
  final double volumeKg;

  /// Null when nothing was moved in the week before.
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final p = percent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Large text moves the kg below.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(label, style: SectionHead.style),
            Text(
              '${fmtThousands(volumeKg)} kg',
              style: SectionHead.style.copyWith(color: Tokens.accent),
            ),
          ],
        ),
        if (p != null)
          Text(
            p == 0
                ? 'Same as the week before'
                : '${fmtSigned(p)}% on the week before',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p > 0
                  ? Tokens.accent
                  : p < 0
                  ? Tokens.coral
                  : Tokens.muted,
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// "Pick two sessions" with a way out, and a shortcut to the latest two.
class _PickBar extends StatelessWidget {
  const _PickBar({
    required this.count,
    required this.latestLabel,
    required this.onLatest,
    required this.onCancel,
  });

  final int count;

  /// Null when there are no two sessions to offer.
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
                count == 0 ? 'Pick two sessions' : '$count of 2 picked',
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
      child: Text(text, style: const TextStyle(color: Tokens.muted)),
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

  /// Every exercise shows, not only the first three.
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
              : const BorderSide(color: Tokens.line, width: 1.5),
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
                          style: const TextStyle(
                            color: Tokens.accent,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      when,
                      style: const TextStyle(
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
                  icon: const Icon(Icons.more_horiz, color: Tokens.muted),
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
