import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/session_change.dart';
import '../logic/stats.dart';
import '../logic/volume_change.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'compare_screen.dart';
import 'edit_session_screen.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/round_back_button.dart';
import 'widgets/set_tokens.dart';
import 'widgets/sheen.dart';

/// The whole minutes of [session], null while it never ended.
int? minutesOf(WorkoutDetail session) {
  final w = session.workout;
  final end = w.endedAt;
  if (end == null) return null;
  return sessionMinutes(w.startedAt, end, [
    for (final e in session.exercises)
      for (final s in e.sets) s.createdAt,
  ]);
}

/// The kg of every set of [session].
double sessionKg(WorkoutDetail session) =>
    toCompareSession(session).exercises
        .fold(0.0, (sum, e) => sum + volumeKg(e.sets));

/// The last session of the same plan before [session], and how much more or
/// less [session] moved. Both are null when there is none to compare with.
({WorkoutDetail? last, int? percent}) changeOnLast(
  WorkoutDetail session,
  List<WorkoutDetail> all,
) {
  // A deleted plan leaves no id and no name, so its sessions cannot be told
  // from those of any other deleted plan.
  final planId = session.workout.planId;
  final now = toCompareSession(session);
  final before = planId == null
      ? null
      : previousSession(now, [
          for (final w in all)
            if (w.workout.planId == planId) toCompareSession(w),
        ]);
  final last = all.where((w) => w.workout.id == before?.id).firstOrNull;
  return (
    last: last,
    percent: last == null || !canCompare(now)
        ? null
        : volumeChange(sessionKg(last), sessionKg(session)).percent,
  );
}

/// [changeOnLast] in words.
String onLastTime(int? percent) => percent == null
    ? ''
    : percent == 0
    ? 'Same as last time'
    : '${fmtSigned(percent)}% on last time';

/// Opens the sets of [session] for changing.
Future<void> editSession(
  BuildContext context,
  WidgetRef ref,
  WorkoutDetail session,
) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => EditSessionScreen(session: session),
    ),
  );
  ref.invalidate(historyProvider);
  ref.invalidate(todayStatsProvider);
}

/// Asks, then deletes [session]. True when it is gone.
Future<bool> deleteSession(
  BuildContext context,
  WidgetRef ref,
  WorkoutDetail session,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Delete this session?'),
      content: const Text('Its sets are removed from your history and progress.'),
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
  if (ok != true) return false;
  final db = await ref.read(databaseProvider.future);
  await db.deleteWorkout(session.workout.id);
  ref.invalidate(historyProvider);
  ref.invalidate(todayStatsProvider);
  return true;
}

/// "Edit session" and "Delete session" of the session called [name].
class SessionMenu extends StatelessWidget {
  const SessionMenu({
    super.key,
    required this.name,
    required this.onEdit,
    required this.onDelete,
    this.filled = false,
  });

  final String name;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// A glassy round button, not bare dots.
  final bool filled;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Options for $name session',
    icon: Icon(Icons.more_horiz, color: filled ? Tokens.text : Tokens.muted),
    padding: EdgeInsets.zero,
    // A background of its own changes colour while pressed.
    style: filled
        ? Sheen.onButton(
            IconButton.styleFrom(
              backgroundColor: Tokens.control,
              fixedSize: const Size.square(44),
              shape: const CircleBorder(),
            ),
            Tokens.control,
            22,
          )
        : null,
    onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'edit', child: Text('Edit session')),
      PopupMenuItem(value: 'delete', child: Text('Delete session')),
    ],
  );
}

/// One finished or past workout: what it moved, then every exercise.
class SessionScreen extends ConsumerWidget {
  const SessionScreen({super.key, required this.sessionId});

  final int sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(historyProvider).value ?? const <WorkoutDetail>[];
    final session = all.where((w) => w.workout.id == sessionId).firstOrNull;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 40),
          children: session == null
              ? const [_Header(title: '')]
              : _content(context, ref, session, all),
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    WorkoutDetail session,
    List<WorkoutDetail> all,
  ) {
    final name = session.planName ?? 'Workout';
    final now = toCompareSession(session);
    final everything = [for (final w in all) toCompareSession(w)];
    final (:last, :percent) = changeOnLast(session, all);
    final sets = now.exercises.fold(0, (n, e) => n + e.sets.length);
    final exercises = now.exercises.length;
    final minutes = minutesOf(session);
    return [
      _Header(
        title: fmtDayDate(session.workout.startedAt),
        menu: SessionMenu(
          name: name,
          filled: true,
          onEdit: () => editSession(context, ref, session),
          onDelete: () async {
            final navigator = Navigator.of(context);
            if (await deleteSession(context, ref, session)) navigator.pop();
          },
        ),
      ),
      Sheen(
        key: const Key('session-card'),
        color: Tokens.hero,
        radius: Tokens.panelRadius,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.side, 22, Tokens.side, 22),
          child: OnHero(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HeroCaption(name, onLastTime(percent)),
                Display(
                  '${fmtThousands(sessionKg(session))} kg',
                  62,
                  color: Tokens.heroAccent,
                  textKey: const Key('session-total'),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    sets == 1 ? '1 set' : '$sets sets',
                    exercises == 1 ? '1 exercise' : '$exercises exercises',
                    if (minutes != null) '$minutes min',
                  ].join(', '),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (last != null && canCompare(now)) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('session-compare'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CompareScreen(
                          first: last,
                          second: session,
                          sessions: all,
                          now: ref.read(clockProvider)(),
                        ),
                      ),
                    ),
                    style: Sheen.onButton(
                      FilledButton.styleFrom(
                        backgroundColor: Tokens.heroAccent,
                        foregroundColor: Tokens.hero,
                        minimumSize: const Size.fromHeight(52),
                        shape: const StadiumBorder(),
                      ),
                      Tokens.heroAccent,
                      Tokens.pill,
                    ),
                    child: Text(
                      'Compare with '
                      '${fmtDayDate(last.workout.startedAt).substring(4)}',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      for (final (i, e) in now.exercises.indexed)
        _ExerciseRow(
          e,
          change: exerciseChange(e, now, everything),
          first: i == 0,
        ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.menu});

  final String title;
  final Widget? menu;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Tokens.side, 0, Tokens.side, 18),
    child: Row(
      children: [
        const RoundBackButton(),
        const SizedBox(width: 14),
        Expanded(child: Display(title, 32)),
        ?menu,
      ],
    ),
  );
}

/// An exercise's name and change, then its sets and what they moved.
class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow(this.exercise, {required this.change, required this.first});

  final CompareExercise exercise;
  final ({bool firstTime, int? percent}) change;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final percent = change.percent;
    final total = exerciseTotal(exercise);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: Tokens.side),
      padding: const EdgeInsets.symmetric(vertical: 12),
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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text(
                exercise.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                change.firstTime
                    ? 'first time'
                    : percent == null
                    ? noChange
                    : '${fmtSigned(percent)}%',
                key: Key('session-change-${exercise.id}'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: percent == null || percent == 0
                      ? Tokens.muted
                      : percent > 0
                      ? Tokens.accent
                      : Tokens.down,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 2,
            children: [
              SetTokens(exercise.sets, bodyweight: exercise.bodyweight),
              Text(
                '${fmtThousands(total)} '
                '${exercise.bodyweight ? 'reps' : 'kg'}',
                style: TextStyle(fontSize: 14, color: Tokens.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
