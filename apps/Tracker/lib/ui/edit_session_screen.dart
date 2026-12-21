import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/format.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'widgets/glass_card.dart';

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

  void _save(_EditSet s) {
    final weight = s.weight;
    final reps = s.reps;
    _queue = _queue.then((_) async {
      final db = await ref.read(databaseProvider.future);
      await db.updateSet(s.id, weight, reps);
    });
  }

  void _change(_EditSet s, {double weight = 0, int reps = 0}) {
    setState(() {
      s.weight = (s.weight + weight).clamp(0, 1000).toDouble();
      s.reps = (s.reps + reps).clamp(1, 999);
    });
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
    // Waits for earlier writes, so set numbers stay in order.
    await _queue;
    final db = await ref.read(databaseProvider.future);
    final id = await db.logSet(
      w.id,
      g.$1.id,
      weight,
      reps,
      w.endedAt ?? w.startedAt,
    );
    if (!mounted) return;
    setState(() => g.$2.add(_EditSet(id, weight, reps)));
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

  void _delete(List<_EditSet> sets, _EditSet s) {
    setState(() => sets.remove(s));
    final gone = !_groups.any((g) => g.$2.isNotEmpty);
    _queue = _queue.then((_) async {
      final db = await ref.read(databaseProvider.future);
      await db.deleteSet(s.id);
    });
    if (gone) {
      _queue.then((_) {
        if (mounted) Navigator.of(context).pop();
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
                IconButton.filledTonal(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.chevron_left),
                ),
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
                            onWeight: (d) => _change(g.$2[i], weight: d),
                            onReps: (d) => _change(g.$2[i], reps: d),
                            onDelete: () => _delete(g.$2, g.$2[i]),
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
    required this.onWeight,
    required this.onReps,
    required this.onDelete,
  });

  final int number;
  final _EditSet set;
  final double step;
  final void Function(double delta) onWeight;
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
              value: fmtKg(set.weight),
              unit: 'kg',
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
  });

  final String keyPrefix;
  final String value;
  final String unit;
  final VoidCallback onDown;
  final VoidCallback onUp;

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
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              key: Key(keyPrefix),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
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
