import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/exercise_catalogue.dart';
import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'compare_screen.dart';
import 'edit_session_screen.dart';
import 'widgets/day_filters.dart';
import 'widgets/glass_card.dart';

List<SetLog> _logs(LoggedExercise e) => [
  for (final s in e.sets) SetLog(s.weightKg, s.reps),
];

double _volume(WorkoutDetail w) =>
    volumeKg([for (final e in w.exercises) ..._logs(e)]);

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

String _weekLabel(DateTime week, DateTime now) {
  final thisWeek = weekStart(now);
  if (week == thisWeek) return 'THIS WEEK';
  if (week == DateTime(thisWeek.year, thisWeek.month, thisWeek.day - 7)) {
    return 'LAST WEEK';
  }
  return 'WEEK OF ${week.day} ${months[week.month - 1].toUpperCase()}';
}

class HistoryView extends ConsumerStatefulWidget {
  const HistoryView({super.key});

  @override
  ConsumerState<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends ConsumerState<HistoryView> {
  ExerciseCategory? _filter; // null = All

  /// The ticked sessions while two are being picked, null otherwise.
  List<WorkoutDetail>? _picked;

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
    setState(() => _picked = null);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CompareScreen(
          first: picked.first,
          second: w,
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

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(historyProvider);
    final now = ref.watch(clockProvider)();
    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Center(child: Text('Could not load history: $e')),
      data: (all) {
        final shown = [
          for (final w in all)
            if (_filter == null || _kind(w) == _filter) w,
        ];
        final canPick = all.where(_hasSets).length >= 2;
        final picked = _picked;
        final list = ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
          children: [
            DayFilters(
              selected: _filter,
              onSelect: (c) => setState(() => _filter = c),
            ),
            if (canPick && picked == null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('compare-start'),
                  onPressed: () => setState(() => _picked = const []),
                  icon: const Icon(Icons.compare_arrows, size: 20),
                  label: const Text('Compare'),
                ),
              )
            else
              const SizedBox(height: 16),
            if (all.isEmpty)
              const _Empty('No sessions yet')
            else if (shown.isEmpty)
              const _Empty('No sessions here')
            else
              ..._weeks(shown, now),
          ],
        );
        // Above the list, so it stays in view while scrolling.
        return Column(
          children: [
            if (picked != null)
              _PickBar(
                count: picked.length,
                onCancel: () => setState(() => _picked = null),
              ),
            Expanded(child: list),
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
    return [
      for (final e in weeks.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 0, 10),
          child: Text(
            '${_weekLabel(e.key, now)} · '
            '${fmtThousands(e.value.fold(0.0, (s, w) => s + _volume(w)))} KG',
            style: const TextStyle(
              color: Tokens.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ),
        for (final w in e.value)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _picked == null
                ? _SessionCard(
                    session: w,
                    onDelete: () => _delete(w),
                    onEdit: () => _edit(w),
                  )
                : _Pickable(
                    key: Key('pick-session-${w.workout.id}'),
                    picked: _isPicked(w),
                    onTap: _hasSets(w) ? () => _tick(w) : null,
                    child: _SessionCard(
                      session: w,
                      trailing: _hasSets(w)
                          ? Icon(
                              _isPicked(w)
                                  ? Icons.check_circle
                                  : Icons.circle_outlined,
                              color: _isPicked(w)
                                  ? Tokens.green
                                  : Tokens.muted,
                            )
                          : const Text(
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

/// "Pick two sessions" with a way out.
class _PickBar extends StatelessWidget {
  const _PickBar({required this.count, required this.onCancel});

  final int count;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 12, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            count == 0 ? 'Pick two sessions' : '$count of 2 picked',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        TextButton(
          key: const Key('compare-cancel'),
          onPressed: onCancel,
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}

/// A session card that can be ticked. [onTap] is null when it cannot be.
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
    padding: const EdgeInsets.only(top: 48),
    child: Center(
      child: Text(text, style: const TextStyle(color: Tokens.muted)),
    ),
  );
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    this.onDelete,
    this.onEdit,
    this.trailing,
  });

  final WorkoutDetail session;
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
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      when,
                      style: const TextStyle(color: Tokens.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              // Wraps at a large text size; the name keeps the other space.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Text(
                  '${fmtThousands(_volume(session))} kg',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: Tokens.green,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (trailing != null)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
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
          const SizedBox(height: 10),
          for (final e in session.exercises)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The name wraps; it is never cut off.
                  Expanded(child: Text(e.exercise.name)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      fmtSets(
                        _logs(e),
                        bodyweight: e.exercise.equipment == 'Bodyweight',
                      ),
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: Tokens.soft),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
