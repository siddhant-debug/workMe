import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/file_tools.dart';
import '../data/muscles.dart';
import '../db/database.dart';
import '../logic/plan_tabs.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'custom_exercise_screen.dart';
import 'muscle_views.dart';
import 'save_failed.dart';
import 'widgets/day_picker.dart';
import 'widgets/panel_page.dart';
import 'widgets/part_head.dart';
import 'widgets/primary_button.dart';
import 'widgets/pushed_top.dart';
import 'widgets/section_head.dart';
import 'widgets/square_button.dart';
import 'widgets/swipe_tabs.dart';

/// The tab of the user's own exercises, after the body parts.
const _customPart = 'Custom';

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

  /// The body part shown, null for all of them.
  String? _part;
  String _query = '';
  bool _searching = false;
  String? _error;
  bool _busy = false;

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
      _part = _customPart;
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
            style: TextButton.styleFrom(foregroundColor: Tokens.coral),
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
    if (_busy) return;
    _busy = true;
    final messenger = ScaffoldMessenger.of(context);
    final tools = ref.read(fileToolsProvider);
    // Outlives this screen, which may be left before the save ends.
    final container = ProviderScope.containerOf(context);
    try {
      final name = _name.text.trim();
      final db = await ref.read(databaseProvider.future);
      final editing = widget.editing;
      final taken = (await db.allDayPlans()).any(
        (p) =>
            p.id != editing?.id && p.name.toLowerCase() == name.toLowerCase(),
      );
      if (taken) {
        _busy = false;
        if (mounted) {
          setState(() => _error = 'A plan with that name already exists.');
        }
        return;
      }
      final ids = [for (final e in _picked) e.id];
      if (editing == null) {
        await db.createPlan(name, ids);
      } else {
        await db.transaction(() async {
          await db.renamePlan(editing.id, name);
          await db.setPlanExercises(editing.id, ids);
        });
      }
      container.invalidate(plansProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e, stack) {
      _busy = false;
      await saveFailed(messenger, tools, e, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalogue = ref.watch(catalogueProvider);
    final parts = [
      for (final g in byBodyPart(
        catalogue.value ?? const <Exercise>[],
        (e) => e.muscle,
      ))
        g.part,
      _customPart,
    ];
    // The swipe takes tabs with ids: here a tab's id is its place.
    final tabs = [
      for (final (i, part) in parts.indexed)
        (planId: i, name: part, exerciseIds: const <int>[]),
    ];
    final at = _part == null ? null : parts.indexOf(_part!);
    void showPart(int? i) =>
        setState(() => _part = i == null ? null : parts[i]);
    final page = Scaffold(
      body: PanelPage(
        bottomInset: 24,
        top: PushedTop(widget.editing == null ? 'New plan' : 'Edit plan'),
        sheet: [
          TextField(
            key: const Key('planName'),
            controller: _name,
            onChanged: (_) => setState(() => _error = null),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'Plan name',
              errorText: _error,
              errorMaxLines: 2,
            ),
          ),
          if (_picked.isNotEmpty) ...[
            const SizedBox(height: 22),
            SectionHead('Your plan (${_picked.length})'),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: _reorder,
              // Flat while it is dragged, with no shadow.
              proxyDecorator: (child, _, _) =>
                  Material(color: Tokens.control, child: child),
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
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Hold the handle and drag to change the order.',
                style: _caption,
              ),
            ),
          ],
          const SizedBox(height: 22),
          const SectionHead('Exercises'),
          Row(
            children: [
              SquareButton(
                key: const Key('plan-search-button'),
                _searching ? Icons.close : Icons.search,
                _searching ? 'Close search' : 'Search exercises',
                () => setState(() {
                  _searching = !_searching;
                  _query = '';
                }),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('add-own-exercise'),
                  onPressed: _addOwn,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                  ),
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
              decoration: const InputDecoration(
                hintText: 'Name, muscle or equipment',
              ),
            ),
          ],
          const SizedBox(height: 14),
          DayPicker(
            ['All', ...parts],
            keyPrefix: 'part',
            selected: at == null ? 0 : at + 1,
            onSelect: (i) => showPart(i == 0 ? null : i - 1),
          ),
          const SizedBox(height: 8),
          catalogue.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('Could not load exercises: $e'),
            data: (all) {
              final own = _part == _customPart;
              final shown = [
                for (final g in byBodyPart(
                  all.where((e) => (!own || e.isCustom) && _matches(e)),
                  (e) => e.muscle,
                ))
                  if (_part == null || own || g.part == _part) g,
              ];
              final empty = own && !all.any((e) => e.isCustom)
                  ? "You haven't made any exercises yet."
                  : 'No exercise matches.';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        empty,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Tokens.muted),
                      ),
                    ),
                  for (final g in shown) ...[
                    if (_part == null) PartHead(g.part),
                    for (final (i, e) in g.items.indexed)
                      _CatalogueRow(
                        exercise: e,
                        picked: _isPicked(e),
                        first: i == 0,
                        onTap: () => _toggle(e),
                        onDelete: e.isCustom ? () => _deleteOwn(e) : null,
                      ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.side, 8, Tokens.side, 12),
          child: PrimaryButton('Save plan', _canSave ? _save : null),
        ),
      ),
    );
    return SwipeTabs(tabs, selected: at, onSelect: showPart, child: page);
  }
}

const _title = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
TextStyle get _caption =>
    TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Tokens.muted);

/// A row of the sheet, with the line above it.
BoxDecoration _line(bool first) => BoxDecoration(
  border: Border(
    top: first ? BorderSide.none : BorderSide(color: Tokens.line, width: 1.5),
  ),
);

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
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: _line(index == 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(exercise.name, style: _title),
                Text(_muscles(exercise), style: _caption),
              ],
            ),
          ),
          SquareButton(Icons.close, 'Remove ${exercise.name}', onRemove),
          ReorderableDragStartListener(
            key: Key('drag-${exercise.id}'),
            index: index,
            child: Padding(
              padding: const EdgeInsets.all(10),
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
    required this.first,
    required this.onTap,
    required this.onDelete,
  });

  final Exercise exercise;
  final bool picked;
  final bool first;
  final VoidCallback onTap;

  /// Set for the user's own exercises only.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: _line(first),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(exercise.name, style: _title),
                  Text(
                    '${_muscles(exercise)} · ${exercise.equipment}',
                    style: _caption,
                  ),
                ],
              ),
            ),
            SquareButton(
              Icons.accessibility_new,
              'Muscles for ${exercise.name}',
              () => showMuscleSheet(context, exercise.name),
            ),
            if (onDelete != null)
              IconButton(
                tooltip: 'Delete ${exercise.name}',
                style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline, color: Tokens.coral),
              ),
            const SizedBox(width: 6),
            Icon(
              picked ? Icons.check_circle : Icons.add_circle_outline,
              color: picked ? Tokens.accent : Tokens.muted,
            ),
          ],
        ),
      ),
    );
  }
}
