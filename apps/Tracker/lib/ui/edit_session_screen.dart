import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/file_tools.dart';
import '../db/database.dart';
import '../logic/format.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'save_failed.dart';
import 'widgets/glass_card.dart';
import 'widgets/round_back_button.dart';
import 'widgets/weight_dialog.dart';

class _EditSet {
  _EditSet(this.id, this.weight, this.reps);
  final int id;
  double weight;
  int reps;
}

/// Fixes the weight and reps of a past session, or removes sets from it.
/// Every change is saved at once; there is no Save button.
class EditSessionScreen extends ConsumerStatefulWidget {
  const EditSessionScreen({super.key, required this.session});

  final WorkoutDetail session;

  @override
  ConsumerState<EditSessionScreen> createState() => _EditSessionScreenState();
}

class _EditSessionScreenState extends ConsumerState<EditSessionScreen> {
  late final List<(Exercise, List<_EditSet>)> _groups;

  // Writes run one after another, so the last tap is the last write.
  Future<void> _queue = Future.value();

  @override
  void initState() {
    super.initState();
    _groups = [
      for (final e in widget.session.exercises)
        (e.exercise, [for (final s in e.sets) _EditSet(s.id, s.weightKg, s.reps)]),
    ];
  }

  /// Adds [write] to the queue. A failed write is reported and the screen
  /// goes back to what is stored; later writes still run.
  Future<void> _enqueue(Future<void> Function(AppDatabase db) write) {
    return _queue = _queue.then((_) async {
      try {
        await write(await ref.read(databaseProvider.future));
      } catch (e, stack) {
        if (!mounted) return;
        await saveFailed(
          ScaffoldMessenger.of(context),
          ref.read(fileToolsProvider),
          e,
          stack,
        );
        await _reload();
      }
    });
  }

  /// The stored sets of this session, so the numbers shown are the real ones.
  Future<void> _reload() async {
    final db = await ref.read(databaseProvider.future);
    final stored = await db.setsOfWorkout(widget.session.workout.id);
    if (!mounted) return;
    setState(() {
      for (final g in _groups) {
        g.$2
          ..clear()
          ..addAll([
            for (final s in stored)
              if (s.exerciseId == g.$1.id) _EditSet(s.id, s.weightKg, s.reps),
          ]);
      }
    });
  }

  void _save(_EditSet s) {
    final weight = s.weight;
    final reps = s.reps;
    _enqueue((db) => db.updateSet(s.id, weight, reps));
  }

  void _change(_EditSet s, {double weight = 0, int reps = 0}) {
    setState(() {
      s.weight = roundKg((s.weight + weight).clamp(0, 1000).toDouble());
      s.reps = (s.reps + reps).clamp(1, 999);
    });
    _save(s);
  }

  Future<void> _typeWeight(_EditSet s, bool bodyweight) async {
    final kg = await askWeight(
      context,
      initial: s.weight,
      bodyweight: bodyweight,
    );
    if (kg == null || !mounted) return;
    setState(() => s.weight = kg);
    _save(s);
  }

  /// A new set is stored at once. It starts as a copy of the last set.
  Future<void> _addSet((Exercise, List<_EditSet>) g) async {
    final last = g.$2.isEmpty ? null : g.$2.last;
    await _insert(g, last?.weight ?? 0, last?.reps ?? minReps);
  }

  Future<void> _insert(
    (Exercise, List<_EditSet>) g,
    double weight,
    int reps,
  ) async {
    final w = widget.session.workout;
    // Queued behind earlier writes, so set numbers stay in order.
    await _enqueue((db) async {
      final id = await db.logSet(
        w.id,
        g.$1.id,
        weight,
        reps,
        w.endedAt ?? w.startedAt,
      );
      if (!mounted) return;
      setState(() => g.$2.add(_EditSet(id, weight, reps)));
    });
  }

  Future<void> _addExercise() async {
    final db = await ref.read(databaseProvider.future);
    final all = await ref.read(catalogueProvider.future);
    if (!mounted) return;
    final taken = {for (final g in _groups) g.$1.id};
    final pick = await showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Tokens.bg,
      builder: (_) => _PickExerciseSheet(
        choices: [
          for (final e in all)
            if (!taken.contains(e.id)) e,
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final last = await db.lastSessionSetsBefore(
      pick.id,
      widget.session.workout.startedAt,
    );
    final target = nextTarget(last, step: stepForEquipment(pick.equipment));
    final group = (pick, <_EditSet>[]);
    _groups.add(group);
    await _insert(group, target?.weightKg ?? 0, target?.reps ?? minReps);
  }

  Future<void> _delete((Exercise, List<_EditSet>) g, _EditSet s) async {
    final sets = g.$2;
    final onlySet = _groups.every((o) => o.$2.every((x) => x == s));
    final load = fmtLoad(s.weight, bodyweight: g.$1.equipment == 'Bodyweight');
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete set ${sets.indexOf(s) + 1}?'),
        content: Text(
          '${g.$1.name}, $load × ${s.reps}.'
          '${onlySet ? ' It is the last set, so the session is deleted too.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('delete-set-confirm'),
            onPressed: () => Navigator.of(dialog).pop(true),
            style: TextButton.styleFrom(foregroundColor: Tokens.coral),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => sets.remove(s));
    final gone = !_groups.any((g) => g.$2.isNotEmpty);
    final done = _enqueue((db) => db.deleteSet(s.id));
    if (gone) {
      done.then((_) {
        // A failed delete puts the set back, and the screen stays.
        if (mounted && !_groups.any((g) => g.$2.isNotEmpty)) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Row(
              children: [
                const RoundBackButton(),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Edit session',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${widget.session.planName ?? 'Workout'} · '
                        '${fmtDayDate(widget.session.workout.startedAt)}',
                        style: const TextStyle(
                          color: Tokens.muted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (final g in _groups)
              if (g.$2.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.$1.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (var i = 0; i < g.$2.length; i++)
                          _SetRow(
                            number: i + 1,
                            set: g.$2[i],
                            step: stepForEquipment(g.$1.equipment),
                            bodyweight: g.$1.equipment == 'Bodyweight',
                            onWeight: (d) => _change(g.$2[i], weight: d),
                            onType: () => _typeWeight(
                              g.$2[i],
                              g.$1.equipment == 'Bodyweight',
                            ),
                            onReps: (d) => _change(g.$2[i], reps: d),
                            onDelete: () => _delete(g, g.$2[i]),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: Key('add-set-${g.$1.id}'),
                            onPressed: () => _addSet(g),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add set'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            OutlinedButton.icon(
              key: const Key('add-exercise'),
              onPressed: _addExercise,
              icon: const Icon(Icons.add),
              label: const Text('Add exercise'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Search list of exercises to add to a past session.
class _PickExerciseSheet extends StatefulWidget {
  const _PickExerciseSheet({required this.choices});

  final List<Exercise> choices;

  @override
  State<_PickExerciseSheet> createState() => _PickExerciseSheetState();
}

class _PickExerciseSheetState extends State<_PickExerciseSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final e in widget.choices)
        if (q.isEmpty || e.name.toLowerCase().contains(q)) e,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  'Add exercise',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  key: const Key('add-search'),
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Tokens.glassFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final e in shown)
                      ListTile(
                        key: Key('add-${e.id}'),
                        title: Text(e.name),
                        subtitle: Text(
                          '${e.category} · ${e.equipment}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Tokens.muted,
                          ),
                        ),
                        onTap: () => Navigator.of(context).pop(e),
                      ),
                    if (shown.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            'No exercise matches.',
                            style: TextStyle(color: Tokens.muted),
                          ),
                        ),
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

class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.number,
    required this.set,
    required this.step,
    required this.bodyweight,
    required this.onWeight,
    required this.onType,
    required this.onReps,
    required this.onDelete,
  });

  final int number;
  final _EditSet set;
  final double step;
  final bool bodyweight;
  final void Function(double delta) onWeight;
  final VoidCallback onType;
  final void Function(int delta) onReps;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final k = 'set-${set.id}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(
              '$number',
              style: const TextStyle(color: Tokens.muted),
            ),
          ),
          Expanded(
            child: _Stepper(
              keyPrefix: '$k-weight',
              value: !bodyweight
                  ? fmtKg(set.weight)
                  : set.weight == 0
                  ? 'BW'
                  : '+${fmtKg(set.weight)}',
              unit: 'kg',
              onType: onType,
              onDown: () => onWeight(-step),
              onUp: () => onWeight(step),
            ),
          ),
          Expanded(
            child: _Stepper(
              keyPrefix: '$k-reps',
              value: '${set.reps}',
              unit: 'reps',
              onDown: () => onReps(-1),
              onUp: () => onReps(1),
            ),
          ),
          // Keeps the bin away from the reps + button.
          const SizedBox(width: 10),
          IconButton(
            key: Key('$k-delete'),
            tooltip: 'Delete set $number',
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, color: Tokens.muted),
          ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.keyPrefix,
    required this.value,
    required this.unit,
    required this.onDown,
    required this.onUp,
    this.onType,
  });

  final String keyPrefix;
  final String value;
  final String unit;
  final VoidCallback onDown;
  final VoidCallback onUp;

  /// Set when the number can be tapped to type it. It is then underlined.
  final VoidCallback? onType;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: Key('$keyPrefix-down'),
          tooltip: '$unit down',
          visualDensity: VisualDensity.compact,
          onPressed: onDown,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        Flexible(
          child: GestureDetector(
            onTap: onType,
            behavior: HitTestBehavior.opaque,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    key: Key(keyPrefix),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      decoration: onType == null
                          ? null
                          : TextDecoration.underline,
                      decorationStyle: TextDecorationStyle.dotted,
                      decorationColor: Tokens.muted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: Key('$keyPrefix-up'),
          tooltip: '$unit up',
          visualDensity: VisualDensity.compact,
          onPressed: onUp,
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );
  }
}
