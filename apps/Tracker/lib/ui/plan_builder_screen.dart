import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/exercise_catalogue.dart';
import '../data/muscles.dart';
import '../db/database.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'custom_exercise_screen.dart';
import 'muscle_views.dart';
import 'widgets/day_filters.dart';
import 'widgets/glass_card.dart';
import 'widgets/round_back_button.dart';

class PlanBuilderScreen extends ConsumerStatefulWidget {
  /// Builds a new plan, or edits [editing].
  const PlanBuilderScreen({super.key, this.editing});

  final DayPlan? editing;

  @override
  ConsumerState<PlanBuilderScreen> createState() => _PlanBuilderScreenState();
}

class _PlanBuilderScreenState extends ConsumerState<PlanBuilderScreen> {
  final _name = TextEditingController();
  final _picked = <Exercise>[];
  ExerciseCategory? _filter;
  String _query = '';
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final plan = widget.editing;
    if (plan != null) {
      _name.text = plan.name;
      _loadPicked(plan.id);
    }
  }

  Future<void> _loadPicked(int planId) async {
    final db = await ref.read(databaseProvider.future);
    final current = await db.exercisesOfPlan(planId);
    if (!mounted) return;
    setState(() => _picked.addAll(current));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canSave => _name.text.trim().isNotEmpty && _picked.isNotEmpty;

  bool _isPicked(Exercise e) => _picked.any((p) => p.id == e.id);

  void _toggle(Exercise e) {
    setState(() {
      _error = null;
      if (_isPicked(e)) {
        _picked.removeWhere((p) => p.id == e.id);
      } else {
        _picked.add(e);
      }
    });
  }

  /// The search matches the name, the muscles or the equipment.
  bool _matches(Exercise e) {
    final q = _query.trim().toLowerCase();
    return '${e.name} ${_muscles(e)} ${e.equipment}'.toLowerCase().contains(q);
  }

  /// Drag and drop: [to] is the index after the dragged row is taken out.
  void _reorder(int from, int to) {
    setState(() => _picked.insert(to, _picked.removeAt(from)));
  }

  Future<void> _addOwn() async {
    final id = await Navigator.of(context).push<int>(
      MaterialPageRoute(builder: (_) => const CustomExerciseScreen()),
    );
    if (id == null) return;
    final all = await ref.refresh(catalogueProvider.future);
    if (!mounted) return;
    setState(() {
      final e = all.firstWhere((x) => x.id == id);
      _filter = null;
      if (!_isPicked(e)) _picked.add(e);
    });
  }

  Future<void> _deleteOwn(Exercise e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete ${e.name}?'),
        content: const Text('Only your own exercises can be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('delete-own-confirm'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final db = await ref.read(databaseProvider.future);
    final done = await db.deleteCustomExercise(e.id);
    if (!mounted) return;
    if (done) {
      ref.invalidate(catalogueProvider);
      setState(() => _picked.removeWhere((p) => p.id == e.id));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('It is in a plan or a session, so it stays.'),
        ),
      );
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final db = await ref.read(databaseProvider.future);
    final editing = widget.editing;
    final taken = (await db.allDayPlans()).any(
      (p) => p.id != editing?.id && p.name.toLowerCase() == name.toLowerCase(),
    );
    if (taken) {
      if (mounted) {
        setState(() => _error = 'A plan with that name already exists.');
      }
      return;
    }
    final ids = [for (final e in _picked) e.id];
    if (editing == null) {
      await db.createPlan(name, ids);
    } else {
      await db.renamePlan(editing.id, name);
      await db.setPlanExercises(editing.id, ids);
    }
    ref.invalidate(plansProvider);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final catalogue = ref.watch(catalogueProvider);
    return Scaffold(
      appBar: backAppBar(widget.editing == null ? 'New plan' : 'Edit plan'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          TextField(
            key: const Key('planName'),
            controller: _name,
            onChanged: (_) => setState(() => _error = null),
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Plan name',
              errorText: _error,
              filled: true,
              fillColor: Tokens.glassFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (_picked.isNotEmpty) ...[
            const SizedBox(height: 20),
            _sectionTitle('Your plan (${_picked.length})'),
            const SizedBox(height: 8),
            GlassCard(
              radius: 22,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: _reorder,
                children: [
                  for (var i = 0; i < _picked.length; i++)
                    _PickedRow(
                      key: ValueKey('picked-${_picked[i].id}'),
                      index: i,
                      exercise: _picked[i],
                      onRemove: () => _toggle(_picked[i]),
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6, left: 4),
              child: Text(
                'Hold the handle and drag to change the order.',
                style: TextStyle(fontSize: 12, color: Tokens.muted),
              ),
            ),
          ],
          const SizedBox(height: 20),
          _sectionTitle('Exercises'),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton.outlined(
                key: const Key('plan-search-button'),
                tooltip: _searching ? 'Close search' : 'Search exercises',
                onPressed: () => setState(() {
                  _searching = !_searching;
                  _query = '';
                }),
                icon: Icon(_searching ? Icons.close : Icons.search),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('add-own-exercise'),
                  onPressed: _addOwn,
                  icon: const Icon(Icons.add),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Add your own exercise'),
                  ),
                ),
              ),
            ],
          ),
          if (_searching) ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('plan-search'),
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Name, muscle or equipment',
                filled: true,
                fillColor: Tokens.glassFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          DayFilters(
            selected: _filter,
            onSelect: (c) => setState(() => _filter = c),
          ),
          const SizedBox(height: 8),
          catalogue.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('Could not load exercises: $e'),
            data: (all) {
              final shown = [
                for (final e in all)
                  if ((_filter == null || e.category == _filter!.name) &&
                      _matches(e))
                    e,
              ];
              return Column(
                children: [
                  if (shown.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No exercise matches.',
                        style: TextStyle(color: Tokens.muted),
                      ),
                    ),
                  for (final e in shown)
                    _CatalogueRow(
                      exercise: e,
                      picked: _isPicked(e),
                      onTap: () => _toggle(e),
                      onDelete: e.isCustom ? () => _deleteOwn(e) : null,
                    ),
                ],
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            onPressed: _canSave ? _save : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: Tokens.red,
              foregroundColor: Colors.white,
            ),
            child: const Text(
              'Save plan',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 1,
      color: Tokens.muted,
    ),
  );
}

/// The main muscles, or the plain muscle group for a name we have no detail on.
String _muscles(Exercise e) {
  final s = muscleInfo(e.name).summary;
  return s.isEmpty ? e.muscle : s;
}

class _PickedRow extends StatelessWidget {
  const _PickedRow({
    super.key,
    required this.index,
    required this.exercise,
    required this.onRemove,
  });

  final int index;
  final Exercise exercise;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exercise.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _muscles(exercise),
                  style: const TextStyle(fontSize: 12, color: Tokens.muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove ${exercise.name}',
            onPressed: onRemove,
            icon: const Icon(Icons.close),
          ),
          ReorderableDragStartListener(
            key: Key('drag-${exercise.id}'),
            index: index,
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Icon(Icons.drag_handle, color: Tokens.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogueRow extends StatelessWidget {
  const _CatalogueRow({
    required this.exercise,
    required this.picked,
    required this.onTap,
    required this.onDelete,
  });

  final Exercise exercise;
  final bool picked;
  final VoidCallback onTap;

  /// Set for the user's own exercises only.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exercise.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_muscles(exercise)} · ${exercise.equipment}',
                    style: const TextStyle(fontSize: 12, color: Tokens.muted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Muscles for ${exercise.name}',
              visualDensity: VisualDensity.compact,
              onPressed: () => showMuscleSheet(context, exercise.name),
              icon: const Icon(
                Icons.accessibility_new,
                size: 20,
                color: Tokens.muted,
              ),
            ),
            if (onDelete != null)
              IconButton(
                tooltip: 'Delete ${exercise.name}',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: Tokens.muted,
                ),
              ),
            Icon(
              picked ? Icons.check_circle : Icons.add_circle_outline,
              color: picked ? Tokens.green : Tokens.muted,
            ),
          ],
        ),
      ),
    );
  }
}
