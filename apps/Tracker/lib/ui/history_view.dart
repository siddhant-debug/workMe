import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/exercise_catalogue.dart';
import '../db/database.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'edit_session_screen.dart';
import 'widgets/glass_card.dart';
import 'workout_screen.dart';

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

  Future<void> _continue(WorkoutDetail w) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutScreen(
          planId: w.workout.planId!,
          resumeWorkoutId: w.workout.id,
        ),
      ),
    );
    ref.invalidate(historyProvider);
    ref.invalidate(todayStatsProvider);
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
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
          children: [
            _Filters(
              selected: _filter,
              onSelect: (c) => setState(() => _filter = c),
            ),
            const SizedBox(height: 16),
            if (all.isEmpty)
              const _Empty('No sessions yet')
            else if (shown.isEmpty)
              const _Empty('No sessions here')
            else
              ..._weeks(shown, now),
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
            child: _SessionCard(
              session: w,
              onDelete: () => _delete(w),
              onEdit: () => _edit(w),
              onContinue: w.workout.planId == null || w.planName == null
                  ? null
                  : () => _continue(w),
            ),
          ),
      ],
    ];
  }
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

class _Filters extends StatelessWidget {
  const _Filters({required this.selected, required this.onSelect});

  final ExerciseCategory? selected;
  final ValueChanged<ExerciseCategory?> onSelect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: [
        _Pill('All', selected == null, () => onSelect(null)),
        for (final c in ExerciseCategory.values)
          _Pill(
            '${c.name[0].toUpperCase()}${c.name.substring(1)}',
            selected == c,
            () => onSelect(c),
          ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.on, this.onTap);

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        decoration: BoxDecoration(
          color: on ? Tokens.green.withValues(alpha: 0.22) : Tokens.glassFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? Tokens.green : Tokens.glassBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: on ? Tokens.green : Tokens.soft,
          ),
        ),
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.onDelete,
    required this.onEdit,
    required this.onContinue,
  });

  final WorkoutDetail session;
  final VoidCallback onDelete;
  final VoidCallback onEdit;

  /// Null when the plan is gone: there is nothing to continue with.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final w = session.workout;
    final name = session.planName ?? 'Workout';
    final end = w.endedAt;
    final minutes = end?.difference(w.startedAt).inMinutes.clamp(1, 1 << 30);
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
              Text(
                '${fmtThousands(_volume(session))} kg',
                style: const TextStyle(
                  color: Tokens.green,
                  fontWeight: FontWeight.w700,
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Options for $name session',
                icon: const Icon(Icons.more_horiz, color: Tokens.muted),
                padding: EdgeInsets.zero,
                onSelected: (v) => switch (v) {
                  'edit' => onEdit(),
                  'continue' => onContinue?.call(),
                  _ => onDelete(),
                },
                itemBuilder: (_) => [
                  if (onContinue != null)
                    const PopupMenuItem(
                      value: 'continue',
                      child: Text('Continue this session'),
                    ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit session'),
                  ),
                  const PopupMenuItem(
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
                  Expanded(
                    flex: 2,
                    child: Text(
                      e.exercise.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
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
