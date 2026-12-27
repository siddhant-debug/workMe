import 'package:flutter/material.dart';

import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/suggestion.dart';
import '../theme/tokens.dart';
import 'widgets/glass_card.dart';
import 'widgets/round_back_button.dart';

/// A session as the comparison logic takes it.
CompareSession toCompareSession(WorkoutDetail w) => (
  id: w.workout.id,
  name: w.planName ?? 'Workout',
  start: w.workout.startedAt,
  finished: w.workout.endedAt != null,
  exercises: [
    for (final e in w.exercises)
      (
        id: e.exercise.id,
        name: e.exercise.name,
        bodyweight: e.exercise.equipment == 'Bodyweight',
        sets: [for (final s in e.sets) SetLog(s.weightKg, s.reps)],
      ),
  ],
);

/// Two workouts side by side, and any exercise of one against any exercise of
/// the other. Nothing here is saved.
class CompareScreen extends StatefulWidget {
  const CompareScreen({
    super.key,
    required this.first,
    required this.second,
    required this.now,
  });

  final WorkoutDetail first;
  final WorkoutDetail second;
  final DateTime now;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  late final WorkoutComparison _c = compareWorkouts(
    toCompareSession(widget.first),
    toCompareSession(widget.second),
  );
  late final String _olderDate = sessionDate(_c.older, _c.newer, widget.now);
  late final String _newerDate = sessionDate(_c.newer, _c.older, widget.now);

  CompareExercise? _older;
  CompareExercise? _newer;

  /// The same exercise in [from], to fill in the side that is still empty.
  CompareExercise? _match(CompareExercise e, List<CompareExercise> from) {
    for (final o in from) {
      if (o.id == e.id) return o;
    }
    return null;
  }

  Future<void> _pick({required bool older}) async {
    final picked = await showModalBottomSheet<CompareExercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Tokens.bg,
      builder: (_) => _PickSheet(
        title: 'Exercise from ${older ? _olderDate : _newerDate}',
        options: pickOptions(
          older ? _newer : _older,
          older ? _c.older.exercises : _c.newer.exercises,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (older) {
        _older = picked;
        _newer ??= _match(picked, _c.newer.exercises);
      } else {
        _newer = picked;
        _older ??= _match(picked, _c.older.exercises);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final older = _older;
    final newer = _newer;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: RoundBackButton(key: Key('compare-back')),
            ),
            const SizedBox(height: 4),
            const Text(
              'Compare',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _SessionHead(
                    key: const Key('compare-older'),
                    session: _c.older,
                    date: _olderDate,
                  ),
                ),
                const _Arrow(),
                Expanded(
                  child: _SessionHead(
                    key: const Key('compare-newer'),
                    session: _c.newer,
                    date: _newerDate,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _Card(
              key: const Key('compare-total'),
              title: 'WHOLE WORKOUT',
              children: [
                for (final r in _c.totals) _Line.row(r),
                const SizedBox(height: 8),
                _Note(switch (_c.same.length) {
                  0 =>
                    'No exercises are the same, so totals only show how much '
                        'you did.',
                  1 => '1 exercise is the same.',
                  final n => '$n exercises are the same.',
                }),
              ],
            ),
            _Card(
              key: const Key('compare-pick'),
              title: 'EXERCISE VS EXERCISE',
              children: [
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _PickButton(
                        key: const Key('pick-older'),
                        date: _olderDate,
                        chosen: older,
                        onTap: () => _pick(older: true),
                      ),
                    ),
                    const _Arrow(),
                    Expanded(
                      child: _PickButton(
                        key: const Key('pick-newer'),
                        date: _newerDate,
                        chosen: newer,
                        onTap: () => _pick(older: false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (older == null || newer == null)
                  const _Note('Pick one exercise from each workout.')
                else
                  _ExerciseLines(compareExercises(older, newer)),
              ],
            ),
            if (_c.same.isNotEmpty) const _Heading('Same exercises'),
            for (final e in _c.same)
              _Card(
                key: Key('compare-exercise-${e.newer.id}'),
                title: e.newer.name,
                name: true,
                children: [_ExerciseLines(e)],
              ),
            if (_c.onlyOlder.isNotEmpty)
              _OnlyCard(
                key: const Key('only-older'),
                date: _olderDate,
                exercises: _c.onlyOlder,
              ),
            if (_c.onlyNewer.isNotEmpty)
              _OnlyCard(
                key: const Key('only-newer'),
                date: _newerDate,
                exercises: _c.onlyNewer,
              ),
          ],
        ),
      ),
    );
  }
}

Color _colorOf(Direction d) => switch (d) {
  Direction.up => Tokens.green,
  Direction.down => Tokens.coral,
  Direction.same || Direction.neutral => Tokens.muted,
};

class _Arrow extends StatelessWidget {
  const _Arrow();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 8),
    child: Text('→', style: TextStyle(color: Tokens.muted, fontSize: 18)),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(color: Tokens.muted, fontSize: 13));
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 0, 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
    ),
  );
}

class _SessionHead extends StatelessWidget {
  const _SessionHead({super.key, required this.session, required this.date});

  final CompareSession session;
  final String date;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        session.name,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      _Note(date),
      if (!session.finished) const _Note('not finished'),
    ],
  );
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.title,
    required this.children,
    this.name = false,
  });

  final String title;
  final List<Widget> children;

  /// The title is an exercise name, not a small label.
  final bool name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SizedBox(
      width: double.infinity,
      child: GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: name
                  ? const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)
                  : const TextStyle(
                      color: Tokens.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
            ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// "Reps   24 → 38   +14". Every part wraps, so nothing is cut off.
class _Line extends StatelessWidget {
  const _Line(this.label, this.before, this.after, this.change);

  _Line.row(CompareRow r) : this(r.label, r.before, r.after, r.change);

  _Line.set(SetPair p)
    : this(
        'Set ${p.number}',
        p.before ?? noChange,
        p.after ?? noChange,
        p.change,
      );

  final String label;
  final String before;
  final String after;
  final Change change;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(label, style: const TextStyle(color: Tokens.muted)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              '$before → $after',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              change.text,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: _colorOf(change.direction),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ExerciseLines extends StatelessWidget {
  const _ExerciseLines(this.comparison);
  final ExerciseComparison comparison;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!comparison.sameExercise)
        const _Note("Different exercises: weights aren't directly comparable."),
      for (final r in comparison.rows) _Line.row(r),
      const Padding(
        padding: EdgeInsets.only(top: 10),
        child: Divider(height: 1, color: Tokens.hairline),
      ),
      for (final p in comparison.sets) _Line.set(p),
    ],
  );
}

class _OnlyCard extends StatelessWidget {
  const _OnlyCard({super.key, required this.date, required this.exercises});

  final String date;
  final List<CompareExercise> exercises;

  @override
  Widget build(BuildContext context) => _Card(
    title: 'ONLY ON ${date.toUpperCase()}',
    children: [
      for (final e in exercises)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(e.name)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  fmtSets(e.sets, bodyweight: e.bodyweight),
                  textAlign: TextAlign.right,
                  style: const TextStyle(color: Tokens.soft),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class _PickButton extends StatelessWidget {
  const _PickButton({
    super.key,
    required this.date,
    required this.chosen,
    required this.onTap,
  });

  final String date;
  final CompareExercise? chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = chosen?.name;
    return Semantics(
      button: true,
      label: 'Exercise from $date: ${name ?? 'none chosen'}',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Tokens.glassFill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: chosen == null ? Tokens.glassBorder : Tokens.green,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Note(date),
              const SizedBox(height: 2),
              Text(
                name ?? 'Choose',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: chosen == null ? Tokens.green : Tokens.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickSheet extends StatelessWidget {
  const _PickSheet({required this.title, required this.options});

  final String title;
  final List<PickOption> options;

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      ),
      for (final (i, o) in options.indexed) ...[
        if (o.group != null && (i == 0 || options[i - 1].group != o.group))
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              switch (o.group!) {
                PickGroup.same => 'SAME',
                PickGroup.similar => 'SIMILAR',
                PickGroup.other => 'OTHERS',
              },
              style: const TextStyle(
                color: Tokens.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ListTile(
          key: Key('pick-item-${o.exercise.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(o.exercise.name),
          subtitle: Text(
            fmtSets(o.exercise.sets, bodyweight: o.exercise.bodyweight),
            style: const TextStyle(color: Tokens.muted),
          ),
          onTap: () => Navigator.of(context).pop(o.exercise),
        ),
      ],
    ],
  );
}
