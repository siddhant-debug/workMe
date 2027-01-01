import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/session_change.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../logic/volume_change.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'compare_screen.dart';
import 'edit_session_screen.dart';
import 'widgets/display.dart';
import 'widgets/panel_page.dart';
import 'widgets/round_back_button.dart';
import 'widgets/session_bar.dart';
import 'widgets/set_row.dart';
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
double sessionKg(WorkoutDetail session) => toCompareSession(
  session,
).exercises.fold(0.0, (sum, e) => sum + volumeKg(e.sets));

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
    final last = changeOnLast(session, all).last;
    final sets = [for (final e in now.exercises) ...e.sets];
    final minutes = minutesOf(session);
    final prefs = ref.watch(prefsProvider).value;
    final equipment = {
      for (final e in session.exercises) e.exercise.id: e.exercise.equipment,
    };
    final heaviest = _heaviest(now);
    return [
      _Header(
        title: fmtDayDate(session.workout.startedAt),
        menu: SessionMenu(
          name: name,
          filled: true,
          onEdit: () async {
            final navigator = Navigator.of(context);
            final page = ModalRoute.of(context)!;
            await editSession(context, ref, session);
            if (!context.mounted) return;
            // Deleting the last set deletes the session, so the page goes too.
            final now = await ref.read(historyProvider.future);
            // Unless Back already closed it while this was loading.
            if (page.isCurrent && now.every((w) => w.workout.id != sessionId)) {
              navigator.pop();
            }
          },
          onDelete: () async {
            final navigator = Navigator.of(context);
            if (await deleteSession(context, ref, session)) navigator.pop();
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _card(context, ref, session, last, all),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _tile('sets', sets.length)),
                const SizedBox(width: 8),
                Expanded(
                  child: _tile('reps', sets.fold(0, (sum, s) => sum + s.reps)),
                ),
                if (minutes != null) ...[
                  const SizedBox(width: 8),
                  Expanded(child: _tile('minutes', minutes)),
                ],
              ],
            ),
            if (heaviest != null) ...[
              const SizedBox(height: 8),
              _HeaviestSet(heaviest.set, heaviest.name),
            ],
          ],
        ),
      ),
      for (final (i, e) in now.exercises.indexed)
        _Exercise(
          e,
          key: Key('session-exercise-${e.id}'),
          before: previousSets(e.id, now, everything),
          // A target from before the exercise was last trained is out of date.
          next: trainedLater(e.id, now, everything)
              ? null
              : prefs?.target(e.sets, stepForEquipment(equipment[e.id]!)),
          first: i == 0,
        ),
    ];
  }

  Widget _card(
    BuildContext context,
    WidgetRef ref,
    WorkoutDetail session,
    WorkoutDetail? last,
    List<WorkoutDetail> all,
  ) {
    final now = toCompareSession(session);
    final kg = sessionKg(session);
    final before = last != null && canCompare(now)
        ? toCompareSession(last)
        : null;
    final lastKg = before == null ? 0.0 : sessionKg(last!);
    final change = volumeChange(lastKg, kg);
    final bars = volumeBars(lastKg, kg);
    final at = ref.read(clockProvider)();
    // Two on one day are told apart by their times.
    String date(CompareSession s, CompareSession other) =>
        sessionDate(s, other, at).substring(4);
    final line = before == null || change.percent == null
        ? null
        : change.kg == 0
        ? 'Same as ${date(before, now)}'
        : [
            '${fmtSigned(change.kg)} kg',
            // A change under half a percent would read as "0%".
            if (change.percent != 0) ', ${fmtSigned(change.percent!)}%',
            ' on ${date(before, now)}',
          ].join();
    return Sheen(
      key: const Key('session-card'),
      color: Tokens.hero,
      radius: Tokens.panelRadius,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: OnHero(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  Text(
                    session.planName ?? 'Workout',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Tokens.onHero,
                    ),
                  ),
                  if (session.workout.endedAt != null) const _DoneBadge(),
                ],
              ),
              const SizedBox(height: 8),
              Display(
                // The same figure as on its bar below.
                '${fmtAmount(kg)} kg',
                64,
                color: Tokens.heroAccent,
                textKey: const Key('session-total'),
              ),
              if (line != null)
                Text(
                  line,
                  key: const Key('session-change'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Tokens.onHero,
                  ),
                ),
              if (before != null && (kg > 0 || lastKg > 0)) ...[
                const SizedBox(height: 10),
                SessionBar(
                  key: const Key('session-older'),
                  title: date(before, now),
                  date: null,
                  unfinished: before.finished ? null : 'not finished',
                  kg: lastKg,
                  share: bars.older,
                  color: SessionBar.olderColor,
                ),
                const SizedBox(height: 10),
                SessionBar(
                  key: const Key('session-newer'),
                  title: date(now, before),
                  date: null,
                  unfinished: now.finished ? null : 'not finished',
                  kg: kg,
                  share: bars.newer,
                  color: Tokens.heroAccent,
                ),
              ],
              if (before != null) ...[
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('session-compare'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CompareScreen(
                        first: last!,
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
                  child: Text('Compare with ${date(before, now)}'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(String label, int value) => Sheen(
    color: Tokens.control,
    radius: 24,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      child: MergeSemantics(
        child: Column(
          children: [
            Display(
              '$value',
              28,
              color: Tokens.text,
              textKey: Key('session-$label'),
            ),
            Text(label, style: TextStyle(fontSize: 13, color: Tokens.soft)),
          ],
        ),
      ),
    ),
  );
}

/// The set with the most weight, bodyweight exercises aside.
({SetLog set, String name})? _heaviest(CompareSession session) {
  ({SetLog set, String name})? heaviest;
  for (final e in session.exercises) {
    final best = e.bodyweight ? null : bestSet(e.sets);
    if (best == null) continue;
    final top = heaviest?.set;
    if (top == null || bestSet([top, best]) == best) {
      heaviest = (set: best, name: e.name);
    }
  }
  return heaviest;
}

class _DoneBadge extends StatelessWidget {
  const _DoneBadge();

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('session-done'),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: Tokens.heroAccent,
      borderRadius: BorderRadius.circular(Tokens.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check, size: 14, color: Tokens.hero),
        const SizedBox(width: 4),
        Text(
          'Done',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Tokens.hero,
          ),
        ),
      ],
    ),
  );
}

class _HeaviestSet extends StatelessWidget {
  const _HeaviestSet(this.set, this.name);

  final SetLog set;
  final String name;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 13, color: Tokens.soft);
    return Sheen(
      key: const Key('session-heaviest'),
      color: Tokens.control,
      radius: 24,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: MergeSemantics(
          child: Row(
            children: [
              Sheen(
                color: Tokens.hero,
                radius: 22,
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.star, size: 22, color: Tokens.onHero),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Heaviest set', style: small),
                    Text(
                      '${fmtLoad(set.weightKg)} × ${set.reps}',
                      key: const Key('session-heaviest-set'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      name,
                      key: const Key('session-heaviest-name'),
                      style: small,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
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

/// An exercise as on the workout screen: its name, what to do next time, then
/// a row a set.
class _Exercise extends StatelessWidget {
  const _Exercise(
    this.exercise, {
    super.key,
    required this.before,
    required this.next,
    required this.first,
  });

  final CompareExercise exercise;

  /// The sets of the last time, null the first time.
  final List<SetLog>? before;

  /// Null when there is no target to give.
  final Target? next;
  final bool first;

  /// The sets stand a little outside the text, as their own rows are padded.
  static const _inset = EdgeInsets.symmetric(horizontal: Tokens.side - 12);
  static const _text = EdgeInsets.symmetric(horizontal: Tokens.side);

  @override
  Widget build(BuildContext context) {
    final bodyweight = exercise.bodyweight;
    final best = bestSet(exercise.sets);
    final bestAt = best == null ? -1 : exercise.sets.indexOf(best);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!first)
          Padding(
            padding: _text,
            child: Divider(color: Tokens.line, thickness: 1.5, height: 1.5),
          ),
        Padding(
          padding: _text.copyWith(top: 22, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                exercise.name,
                style: const TextStyle(
                  fontSize: 30,
                  height: 1.05,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 10,
                children: [
                  if (next case final target?)
                    TargetLine(
                      target,
                      label: 'Next time',
                      bodyweight: bodyweight,
                      textKey: Key('session-next-${exercise.id}'),
                    ),
                  Text(
                    '${fmtAmount(exerciseTotal(exercise))} '
                    '${bodyweight ? 'reps' : 'kg'}',
                    key: Key('session-kg-${exercise.id}'),
                    style: TextStyle(fontSize: 14, color: Tokens.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: _inset.copyWith(bottom: 14),
          child: Column(
            children: [
              for (final (i, set) in exercise.sets.indexed)
                _row(i, set, best: i == bestAt),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(int i, SetLog set, {required bool best}) {
    var note = '';
    var color = Tokens.muted;
    final earlier = before;
    if (earlier == null) {
      if (i == 0) note = 'First time';
    } else if (i < earlier.length) {
      final change = setChange(earlier[i], set);
      note = change.direction == Direction.same
          ? 'Same as last time'
          : change.text;
      if (change.direction == Direction.up) color = Tokens.accent;
      if (change.direction == Direction.down) color = Tokens.down;
    }
    return SetRow(
      number: i + 1,
      value: fmtSet(set, bodyweight: exercise.bodyweight),
      valueColor: best ? Tokens.accent : Tokens.text,
      note: note,
      noteColor: color,
      current: best,
    );
  }
}
