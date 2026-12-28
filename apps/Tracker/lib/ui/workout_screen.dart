import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auto_backup.dart';
import '../data/file_tools.dart';
import '../data/muscles.dart';
import '../data/screen_awake.dart';
import '../db/database.dart';
import '../logic/format.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'save_failed.dart';
import 'widgets/glass_card.dart';
import 'widgets/round_back_button.dart';
import 'widgets/weight_dialog.dart';

class _Done {
  _Done(this.id, this.weightKg, this.reps);

  final int id;
  double weightKg;
  int reps;
}

class _Row {
  _Row(
    this.exercise,
    this.last,
    this.target, {
    this.note = '',
    required this.planExerciseId,
  }) : weight = target?.weightKg ?? 0,
       reps = target?.reps ?? minReps;

  final Exercise exercise;

  /// The plan's exercise this page stands for. It differs from [exercise]
  /// after a swap for this workout only, and is null when the page is not
  /// from the plan.
  final int? planExerciseId;

  /// What one tap on the weight buttons changes, by equipment.
  double get step => stepForEquipment(exercise.equipment);

  /// The user's note on this exercise ("seat 4"), empty when none.
  String note;
  final List<SetLog> last;
  final Target? target;
  final List<_Done> done = [];
  double weight;
  int reps;

  /// Index of the logged set being edited, or null. While editing, the
  /// steppers hold that set; what they held before is kept here.
  int? editing;
  double _savedWeight = 0;
  int _savedReps = 0;

  void startEdit(int i) {
    if (editing == null) {
      _savedWeight = weight;
      _savedReps = reps;
    }
    editing = i;
    weight = done[i].weightKg;
    reps = done[i].reps;
  }

  void endEdit() {
    weight = _savedWeight;
    reps = _savedReps;
    editing = null;
  }

  /// For these the weight is the extra weight on top of the body.
  bool get bodyweight => exercise.equipment == 'Bodyweight';

  /// Rows in the table: at least the 3 sets of the rule, as many as last
  /// time, and always one for the set being done.
  int get rowCount {
    var n = requiredSets;
    if (last.length > n) n = last.length;
    if (done.length + 1 > n) n = done.length + 1;
    return n;
  }
}

String _mmss(int seconds) {
  final m = (seconds ~/ 60).toString().padLeft(2, '0');
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({super.key, required this.planId, this.resumeWorkoutId});

  final int planId;

  /// A session to carry on: its sets are loaded and new sets go into it.
  final int? resumeWorkoutId;

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen> {
  PageController _pages = PageController();
  List<_Row>? _rows;
  String _planName = '';
  late int? _workoutId = widget.resumeWorkoutId;
  int _page = 0;
  // Both counts are read from the clock, not counted up: iOS pauses the app
  // while the phone is locked.
  late final DateTime _openedAt;
  DateTime? _restFrom; // null until the first set is logged
  Timer? _timer; // only redraws

  bool _writing = false;
  DateTime? _lastTap;
  // A continued session keeps its own start, so "last time" stays the
  // session before it.
  DateTime _startedAt = DateTime.now();

  late final ScreenAwake _awake;

  Future<void> _keepAwakeIfWanted() async {
    final prefs = await ref.read(prefsProvider.future);
    if (prefs.keepAwake && mounted) await _awake.set(true);
  }

  DateTime _now() => ref.read(clockProvider)();

  int _secondsSince(DateTime t) {
    final s = _now().difference(t).inSeconds;
    return s < 0 ? 0 : s;
  }

  /// Runs one tap's work. A second tap while it runs, or right after it, is
  /// a double tap and does nothing.
  Future<void> _once(Future<void> Function() action) async {
    final now = _now();
    final last = _lastTap;
    if (_writing) return;
    if (last != null &&
        now.difference(last).abs() < ref.read(tapGapProvider)) {
      return;
    }
    _lastTap = now;
    _writing = true;
    try {
      await action();
    } catch (e, stack) {
      await _failed(e, stack);
    } finally {
      _writing = false;
    }
  }

  Future<void> _failed(Object error, StackTrace stack) async {
    if (!mounted) return;
    await saveFailed(
      ScaffoldMessenger.of(context),
      ref.read(fileToolsProvider),
      error,
      stack,
    );
  }

  @override
  void initState() {
    super.initState();
    _openedAt = _now();
    _awake = ref.read(screenAwakeProvider);
    _keepAwakeIfWanted();
    _load();
    if (ref.read(timersEnabledProvider)) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _awake.set(false);
    _pages.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = await ref.read(databaseProvider.future);
    final plans = await db.allDayPlans();
    final plan = plans.firstWhere((p) => p.id == widget.planId);
    final exercises = await db.exercisesOfPlan(widget.planId);
    final inPlan = {for (final e in exercises) e.id};
    final resumeId = widget.resumeWorkoutId;
    final logged = <SetEntry>[];
    if (resumeId != null) {
      _startedAt = (await db.workoutById(resumeId)).startedAt;
      logged.addAll(await db.setsOfWorkout(resumeId));
      // Exercises added in History or swapped out of the plan still show.
      final byId = {for (final e in await db.catalogue()) e.id: e};
      final known = {for (final e in exercises) e.id};
      for (final s in logged) {
        if (known.add(s.exerciseId)) exercises.add(byId[s.exerciseId]!);
      }
    }
    final rows = <_Row>[];
    for (final e in exercises) {
      final last = await db.lastSessionSetsBefore(e.id, _startedAt);
      final row = _Row(
        e,
        last,
        nextTarget(last, step: stepForEquipment(e.equipment)),
        note: await db.noteOf(e.id),
        planExerciseId: inPlan.contains(e.id) ? e.id : null,
      );
      for (final s in logged) {
        if (s.exerciseId == e.id) row.done.add(_Done(s.id, s.weightKg, s.reps));
      }
      if (row.done.isNotEmpty) {
        // The next set starts from the one just done, as in a live workout.
        row.weight = row.done.last.weightKg;
        row.reps = row.done.last.reps;
      }
      rows.add(row);
    }
    // Open on the first exercise that is not finished.
    var start = rows.indexWhere((r) => r.done.length < requiredSets);
    if (start < 0) start = 0;
    if (!mounted) return;
    setState(() {
      _planName = plan.name;
      _rows = rows;
      _page = start;
      if (start > 0) {
        _pages.dispose();
        _pages = PageController(initialPage: start);
      }
    });
  }

  Future<void> _logSet(_Row row) async {
    final db = await ref.read(databaseProvider.future);
    // The workout is stored with its first set, so an unused screen
    // leaves nothing behind. Both writes happen or neither does.
    final (workoutId, id) = await db.transaction(() async {
      final workoutId =
          _workoutId ?? await db.startWorkout(widget.planId, _startedAt);
      final id = await db.logSet(
        workoutId,
        row.exercise.id,
        row.weight,
        row.reps,
        DateTime.now(),
      );
      return (workoutId, id);
    });
    _workoutId = workoutId;
    // Felt without looking: the set is saved.
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() {
      row.done.add(_Done(id, row.weight, row.reps));
      _restFrom = _now();
    });
  }

  Future<void> _removeSet(_Row row, _Done set) async {
    final db = await ref.read(databaseProvider.future);
    final workoutGone = await db.deleteSet(set.id);
    // A session with no sets left is deleted; the next set starts a new one.
    if (workoutGone) _workoutId = null;
    if (!mounted) return;
    setState(() {
      row.done.remove(set);
      if (row.editing != null) row.endEdit();
    });
  }

  /// Saves the steppers' weight and reps into the set being edited.
  Future<void> _updateSet(_Row row) async {
    final set = row.done[row.editing!];
    final db = await ref.read(databaseProvider.future);
    await db.updateSet(set.id, row.weight, row.reps);
    if (!mounted) return;
    setState(() {
      set.weightKg = row.weight;
      set.reps = row.reps;
      row.endEdit();
    });
  }

  /// Replaces the exercise on page [i], for this workout and optionally for
  /// the plan. Only before its first set: logged sets stay with their exercise.
  Future<void> _swap(int i) async {
    final rows = _rows!;
    final db = await ref.read(databaseProvider.future);
    final all = await ref.read(catalogueProvider.future);
    if (!mounted) return;
    final taken = {for (final r in rows) r.exercise.id};
    final pick = await showModalBottomSheet<_SwapPick>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Tokens.bg,
      builder: (_) => _SwapSheet(
        current: rows[i].exercise,
        choices: [
          for (final e in all)
            if (!taken.contains(e.id)) e,
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final last = await db.lastSessionSetsBefore(pick.exercise.id, _startedAt);
    var planExerciseId = rows[i].planExerciseId;
    if (pick.updatePlan) {
      // Change this one exercise in the plan as it is stored. The other pages
      // may hold swaps meant for this workout only.
      final ids = [
        for (final e in await db.exercisesOfPlan(widget.planId)) e.id,
      ];
      final at = planExerciseId == null ? -1 : ids.indexOf(planExerciseId);
      if (!ids.contains(pick.exercise.id)) {
        at < 0 ? ids.add(pick.exercise.id) : ids[at] = pick.exercise.id;
      } else if (at >= 0 && ids[at] != pick.exercise.id) {
        ids.removeAt(at); // the new one is already in the plan
      }
      await db.setPlanExercises(widget.planId, ids);
      planExerciseId = pick.exercise.id;
      ref
        ..invalidate(plansProvider)
        ..invalidate(todayStatsProvider);
    }
    if (!mounted) return;
    final note = await db.noteOf(pick.exercise.id);
    if (!mounted) return;
    setState(
      () => rows[i] = _Row(
        pick.exercise,
        last,
        nextTarget(last, step: stepForEquipment(pick.exercise.equipment)),
        note: note,
        planExerciseId: planExerciseId,
      ),
    );
  }

  Future<void> _saveNote(_Row row, String text) async {
    final db = await ref.read(databaseProvider.future);
    try {
      await db.setNote(row.exercise.id, text);
    } catch (e, stack) {
      await _failed(e, stack);
      return;
    }
    if (!mounted) return;
    setState(() => row.note = text.trim());
  }

  Future<void> _leave() async {
    final id = _workoutId;
    if (id != null) {
      final finish = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Finish workout?'),
          content: const Text(
            'You can continue it later today from the Today tab.',
          ),
          actions: [
            TextButton(
              key: const Key('keep-going'),
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Keep going'),
            ),
            TextButton(
              key: const Key('finish-confirm'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Finish'),
            ),
          ],
        ),
      );
      if (finish != true || !mounted) return;
      final db = await ref.read(databaseProvider.future);
      // The sets are already saved, so the screen closes even if this fails.
      try {
        await db.finishWorkout(id, DateTime.now());
      } catch (e, stack) {
        await _failed(e, stack);
      }
      // The copy must never stop a workout from finishing.
      try {
        if (ref.read(prefsProvider).value?.autoBackup ?? true) {
          final docs = await ref.read(fileToolsProvider).documentsFolder();
          await writeAutoBackup(db, docs, DateTime.now());
        }
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _next() => _pages.nextPage(
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        // Only dialogs and sheets take text here, and they make their own
        // room for the keyboard.
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: rows == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    _Header(
                      plan: _planName,
                      position: 'Exercise ${_page + 1} of ${rows.length}',
                      elapsed: _mmss(_secondsSince(_openedAt)),
                      onBack: _leave,
                    ),
                    Expanded(
                      child: PageView.builder(
                        controller: _pages,
                        itemCount: rows.length,
                        onPageChanged: (i) => setState(() => _page = i),
                        itemBuilder: (_, i) => _ExercisePage(
                          key: ValueKey('page-${rows[i].exercise.id}'),
                          row: rows[i],
                          rest: _restFrom == null
                              ? null
                              : _secondsSince(_restFrom!),
                          showRest:
                              ref.watch(prefsProvider).value?.restTimer ?? true,
                          onSwap: () => _swap(i),
                          onNote: (text) => _saveNote(rows[i], text),
                          nextName: i + 1 < rows.length
                              ? rows[i + 1].exercise.name
                              : null,
                          onNext: _next,
                          onFinish: _leave,
                          onLog: () => _once(() => _logSet(rows[i])),
                          onRemove: (s) =>
                              _once(() => _removeSet(rows[i], s)),
                          onUpdate: () => _once(() => _updateSet(rows[i])),
                          onCancel: () => _once(
                            () async => setState(rows[i].endEdit),
                          ),
                        ),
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
  const _Header({
    required this.plan,
    required this.position,
    required this.elapsed,
    required this.onBack,
  });

  final String plan;
  final String position;
  final String elapsed;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          RoundBackButton(onPressed: onBack),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  position,
                  style: const TextStyle(fontSize: 12, color: Tokens.muted),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Tokens.glassFill,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Tokens.glassBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.circle, size: 7, color: Tokens.coral),
                const SizedBox(width: 6),
                Text(
                  elapsed,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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

class _SwapPick {
  const _SwapPick(this.exercise, this.updatePlan);

  final Exercise exercise;
  final bool updatePlan;
}

/// Pick another exercise to do instead of [current].
class _SwapSheet extends StatefulWidget {
  const _SwapSheet({required this.current, required this.choices});

  final Exercise current;
  final List<Exercise> choices;

  @override
  State<_SwapSheet> createState() => _SwapSheetState();
}

class _SwapSheetState extends State<_SwapSheet> {
  String _query = '';
  bool _sameGroup = true;
  bool _updatePlan = false;

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final e in widget.choices)
        if ((!_sameGroup || e.category == widget.current.category) &&
            (q.isEmpty || e.name.toLowerCase().contains(q)))
          e,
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(
                  'Swap ${widget.current.name}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  key: const Key('swap-search'),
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
              SwitchListTile(
                key: const Key('swap-same-group'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: Text(
                  'Only ${widget.current.category} exercises',
                  style: const TextStyle(fontSize: 14),
                ),
                value: _sameGroup,
                onChanged: (v) => setState(() => _sameGroup = v),
              ),
              SwitchListTile(
                key: const Key('swap-update-plan'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: const Text(
                  'Also change the plan',
                  style: TextStyle(fontSize: 14),
                ),
                subtitle: const Text(
                  'Off: only this workout.',
                  style: TextStyle(fontSize: 12, color: Tokens.muted),
                ),
                value: _updatePlan,
                onChanged: (v) => setState(() => _updatePlan = v),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final e in shown)
                      ListTile(
                        key: Key('swap-${e.id}'),
                        title: Text(e.name),
                        subtitle: Text(
                          '${muscleInfo(e.name).summary.isEmpty ? e.muscle : muscleInfo(e.name).summary}'
                          ' · ${e.equipment}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Tokens.muted,
                          ),
                        ),
                        onTap: () =>
                            Navigator.of(context).pop(_SwapPick(e, _updatePlan)),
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

class _ExercisePage extends StatefulWidget {
  const _ExercisePage({
    super.key,
    required this.row,
    required this.showRest,
    required this.onSwap,
    required this.onNote,
    required this.rest,
    required this.nextName,
    required this.onNext,
    required this.onFinish,
    required this.onLog,
    required this.onRemove,
    required this.onUpdate,
    required this.onCancel,
  });

  final _Row row;
  final bool showRest;
  final VoidCallback onSwap;

  /// Saves the exercise's note. An empty text removes it.
  final Future<void> Function(String text) onNote;
  final int? rest;
  final String? nextName;
  final VoidCallback onNext;
  final VoidCallback onFinish;
  final Future<void> Function() onLog;
  final Future<void> Function(_Done) onRemove;
  final Future<void> Function() onUpdate;
  final VoidCallback onCancel;

  @override
  State<_ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<_ExercisePage> {
  Future<void> _editNote() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(initial: widget.row.note),
    );
    if (text != null) await widget.onNote(text);
  }

  Future<void> _typeWeight() async {
    final row = r;
    final kg = await askWeight(
      context,
      initial: row.weight,
      bodyweight: row.bodyweight,
    );
    if (kg != null && mounted) setState(() => row.weight = kg);
  }

  _Row get r => widget.row;

  String _kg(double w) =>
      r.bodyweight ? (w == 0 ? 'BW' : '+${fmtKg(w)}') : fmtKg(w);

  @override
  Widget build(BuildContext context) {
    final t = r.target;
    final current = r.done.length; // index of the row being done
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      r.exercise.name,
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    key: const Key('exercise-menu'),
                    tooltip: 'More',
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (_) => widget.onSwap(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'swap',
                        enabled: r.done.isEmpty,
                        child: Text(
                          r.done.isEmpty
                              ? 'Swap exercise'
                              : 'Swap (only before the first set)',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Text(
                '${r.exercise.equipment} · '
                '${muscleInfo(r.exercise.name).summary.isEmpty ? r.exercise.muscle.toLowerCase() : muscleInfo(r.exercise.name).summary.toLowerCase()}',
                style: const TextStyle(fontSize: 13, color: Tokens.muted),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('note-button'),
                  onPressed: _editNote,
                  icon: Icon(
                    r.note.isEmpty ? Icons.note_add_outlined : Icons.sticky_note_2,
                    size: 16,
                  ),
                  label: Text(
                    r.note.isEmpty ? 'Add note' : r.note,
                    key: const Key('note-text'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.left,
                  ),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    alignment: Alignment.centerLeft,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _TargetCard(
                row: r,
                onSame: r.last.isEmpty || r.editing != null
                    ? null
                    : () => setState(() {
                        // The set being done now, or the last one last time.
                        final i = r.done.length < r.last.length
                            ? r.done.length
                            : r.last.length - 1;
                        r.weight = r.last[i].weightKg;
                        r.reps = r.last[i].reps;
                      }),
              ),
              const SizedBox(height: 12),
              GlassCard(
                radius: 22,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(
                  children: [
                    const _TableHead(),
                    for (var i = 0; i < r.rowCount; i++)
                      _SetRow(
                        number: i + 1,
                        previous: i < r.last.length
                            ? '${_kg(r.last[i].weightKg)} × ${r.last[i].reps}'
                            : '—',
                        kg: i == r.editing
                            ? _kg(r.weight)
                            : i < current
                            ? _kg(r.done[i].weightKg)
                            : i == current && r.editing == null
                            ? _kg(r.weight)
                            : (t == null ? '—' : _kg(t.weightKg)),
                        reps: i == r.editing
                            ? '${r.reps}'
                            : i < current
                            ? '${r.done[i].reps}'
                            : i == current && r.editing == null
                            ? '${r.reps}'
                            : (t == null ? '—' : '${t.reps}'),
                        state: i == r.editing
                            ? _RowState.current
                            : i < current
                            ? _RowState.done
                            : i == current && r.editing == null
                            ? _RowState.current
                            : _RowState.later,
                        // Tap a logged set to edit or delete it.
                        onTap: i < current
                            ? () => setState(() => r.startEdit(i))
                            : null,
                      ),
                  ],
                ),
              ),
              if (r.done.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    r.editing == null
                        ? 'Tap a logged set to edit or delete it'
                        : 'Editing set ${r.editing! + 1}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Tokens.muted),
                  ),
                ),
            ],
          ),
        ),
        // Always on screen, however long the set table is.
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            children: [
              GlassCard(
                radius: 18,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 2,
                ),
                child: Row(
                  children: [
                    if (widget.showRest) ...[
                      const Icon(Icons.timer_outlined, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        widget.rest == null
                            ? 'Rest ready'
                            : 'Rest ${_mmss(widget.rest!)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: widget.nextName == null
                              ? widget.onFinish
                              : widget.onNext,
                          child: Text(
                            widget.nextName == null
                                ? 'Finish'
                                : 'Next: ${widget.nextName}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _StepperCard(
                      label: r.bodyweight ? 'Extra weight (kg)' : 'Weight (kg)',
                      valueKey: const Key('weight-value'),
                      value: r.bodyweight && r.weight == 0
                          ? 'BW'
                          : fmtKg(r.weight),
                      upTip: 'Weight up',
                      downTip: 'Weight down',
                      onType: _typeWeight,
                      onUp: () =>
                          setState(() => r.weight = roundKg(r.weight + r.step)),
                      onDown: () => setState(
                        () => r.weight = r.weight > r.step
                            ? roundKg(r.weight - r.step)
                            : 0,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StepperCard(
                      label: 'Reps',
                      valueKey: const Key('reps-value'),
                      value: '${r.reps}',
                      upTip: 'Reps up',
                      downTip: 'Reps down',
                      onUp: () => setState(() => r.reps += 1),
                      onDown: () => setState(() {
                        if (r.reps > 1) r.reps -= 1;
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () async {
                  if (r.editing == null) {
                    await widget.onLog();
                  } else {
                    await widget.onUpdate();
                  }
                  if (mounted) setState(() {});
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: Tokens.red,
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  r.editing == null
                      ? 'Log set ${r.done.length + 1}'
                      : 'Update set ${r.editing! + 1}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (r.editing != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () async {
                          await widget.onRemove(r.done[r.editing!]);
                          if (mounted) setState(() {});
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: Tokens.coral,
                        ),
                        child: Text('Delete set ${r.editing! + 1}'),
                      ),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: widget.onCancel,
                        child: const Text('Cancel'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Asks for the note text. Pops the new text, or nothing on Cancel.
class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.initial});

  final String initial;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _c = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Note'),
      content: TextField(
        key: const Key('note-field'),
        controller: _c,
        autofocus: true,
        maxLength: 120,
        maxLines: 2,
        decoration: const InputDecoration(
          hintText: 'Seat 4, left shoulder pinches...',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('note-save'),
          onPressed: () => Navigator.of(context).pop(_c.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _TargetCard extends StatelessWidget {
  const _TargetCard({required this.row, required this.onSame});

  final _Row row;

  /// Puts last time's numbers for this set into the steppers. Null hides it.
  final VoidCallback? onSame;

  @override
  Widget build(BuildContext context) {
    final t = row.target;
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "TODAY'S TARGET",
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w700,
              color: Tokens.green,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            t == null
                ? 'No history yet'
                : '${fmtLoad(t.weightKg, bodyweight: row.bodyweight)} × ${t.reps}',
            key: const Key('target-value'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          // On its own line: sets at different weights make a long text.
          if (row.last.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                const Text(
                  'Last time',
                  style: TextStyle(fontSize: 13, color: Tokens.muted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    fmtSets(row.last, bodyweight: row.bodyweight),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ],
          if (onSame != null)
            TextButton.icon(
              key: const Key('same-as-last'),
              onPressed: onSame,
              icon: const Icon(Icons.content_copy, size: 16),
              label: const Text('Same as last time'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 36),
                alignment: Alignment.centerLeft,
              ),
            ),
        ],
      ),
    );
  }
}

class _TableHead extends StatelessWidget {
  const _TableHead();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 11,
      letterSpacing: 0.6,
      fontWeight: FontWeight.w700,
      color: Tokens.muted,
    );
    return const Padding(
      padding: EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(width: 34, child: Text('SET', softWrap: false, style: style)),
          Expanded(flex: 3, child: Text('PREVIOUS', style: style)),
          Expanded(flex: 2, child: Text('KG', style: style)),
          Expanded(flex: 2, child: Text('REPS', style: style)),
          SizedBox(width: 44),
        ],
      ),
    );
  }
}

enum _RowState { done, current, later }

class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.number,
    required this.previous,
    required this.kg,
    required this.reps,
    required this.state,
    required this.onTap,
  });

  final int number;
  final String previous;
  final String kg;
  final String reps;
  final _RowState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final later = state == _RowState.later;
    final colour = later ? Tokens.muted : Tokens.text;
    final isCurrent = state == _RowState.current;
    return GestureDetector(
      key: Key('set-$number-row'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: isCurrent ? Tokens.red.withValues(alpha: 0.18) : null,
          borderRadius: BorderRadius.circular(12),
          border: isCurrent
              ? Border.all(color: Tokens.red.withValues(alpha: 0.6))
              : null,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                '$number',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w700, color: colour),
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                previous,
                style: const TextStyle(fontSize: 12, color: Tokens.muted),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                kg,
                key: Key('set-$number-kg'),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colour,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                reps,
                key: Key('set-$number-reps'),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colour,
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: state == _RowState.done
                  ? const Center(
                      child: CircleAvatar(
                        radius: 13,
                        backgroundColor: Tokens.greenDeep,
                        child: Icon(Icons.check, size: 16, color: Tokens.text),
                      ),
                    )
                  : Center(
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isCurrent
                                ? Tokens.coral
                                : Tokens.glassBorder,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepperCard extends StatelessWidget {
  const _StepperCard({
    required this.label,
    required this.valueKey,
    required this.value,
    required this.upTip,
    required this.downTip,
    required this.onUp,
    required this.onDown,
    this.onType,
  });

  final String label;
  final Key valueKey;
  final String value;
  final String upTip;
  final String downTip;
  final VoidCallback onUp;
  final VoidCallback onDown;

  /// Set when the number can be tapped to type it. It is then underlined.
  final VoidCallback? onType;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Tokens.muted),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                tooltip: downTip,
                onPressed: onDown,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: onType,
                  behavior: HitTestBehavior.opaque,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      key: valueKey,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 28,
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
              IconButton(
                tooltip: upTip,
                onPressed: onUp,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
