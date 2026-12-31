import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auto_backup.dart';
import '../data/file_tools.dart';
import '../data/muscles.dart';
import '../logic/plan_tabs.dart';
import '../data/screen_awake.dart';
import '../db/database.dart';
import '../logic/compare.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../logic/workout_summary.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'finished_screen.dart';
import 'save_failed.dart';
import 'widgets/glass.dart';
import 'widgets/press_shrink.dart';
import 'widgets/primary_button.dart';
import 'widgets/round_back_button.dart';
import 'widgets/sheen.dart';
import 'widgets/sheet_row.dart';
import 'widgets/square_button.dart';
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
    required AppPrefs prefs,
  }) : weight = target?.weightKg ?? 0,
       reps = target?.reps ?? prefs.repsLow,
       planned = last.length > prefs.sets ? last.length : prefs.sets;

  /// Sets to do: the number from setup, or as many as last time.
  final int planned;

  /// Sets asked for on top of [planned], with "Add a set".
  int extra = 0;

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

  /// Sets the screen asks for.
  int get asked => planned + extra;

  /// Every set asked for is logged, and none is being edited.
  bool get finished => editing == null && done.length >= asked;

  int get rowCount => done.length > asked ? done.length : asked;
}

String _mmss(int seconds) {
  final m = (seconds ~/ 60).toString().padLeft(2, '0');
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// Below this height the bottom panel is drawn smaller, so that the set rows
/// still show above it.
const _shortScreen = 750.0;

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
    if (last != null && now.difference(last).abs() < ref.read(tapGapProvider)) {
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
    final prefs = await ref.read(prefsProvider.future);
    for (final e in exercises) {
      final last = await db.lastSessionSetsBefore(e.id, _startedAt);
      final row = _Row(
        e,
        last,
        prefs.target(last, stepForEquipment(e.equipment)),
        prefs: prefs,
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
    var start = rows.indexWhere((r) => !r.finished);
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

  /// A light tap under the finger.
  static void _feel() => unawaited(HapticFeedback.lightImpact());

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
    _feel();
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

  /// Removes the newest set and puts its numbers back in the steppers.
  Future<void> _undo(_Row row) async {
    final set = row.done.last;
    await _removeSet(row, set);
    if (!mounted) return;
    setState(() {
      row.weight = set.weightKg;
      row.reps = set.reps;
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
    final prefs = await ref.read(prefsProvider.future);
    if (!mounted) return;
    setState(
      () => rows[i] = _Row(
        pick.exercise,
        last,
        prefs.target(last, stepForEquipment(pick.exercise.equipment)),
        prefs: prefs,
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
            'If you finish by mistake, you can reopen it today from the Today '
            'tab.',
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
      if (mounted) _showFinished();
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Puts the Finished screen in the place of this one.
  void _showFinished() {
    final rows = _rows!;
    final finished = FinishedScreen(
      planName: _planName,
      summary: summariseWorkout([
        for (final r in rows)
          (
            name: r.exercise.name,
            last: r.last,
            target: r.target,
            done: [for (final s in r.done) SetLog(s.weightKg, s.reps)],
          ),
      ]),
      bodyweight: {
        for (final r in rows)
          if (r.bodyweight) r.exercise.name,
      },
    );
    final navigator = Navigator.of(context);
    final here = ModalRoute.of(context);
    // Something opened while saving must not be what gets replaced.
    navigator.popUntil((route) => route == here);
    unawaited(
      navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => finished),
      ),
    );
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
                          // The footer's and the finished panel's buttons
                          // appear where Log and Cancel were, so a double tap
                          // must not reach them.
                          onNext: () => _once(() async {
                            _feel();
                            _next();
                          }),
                          onAddSet: () => _once(() async {
                            _feel();
                            setState(
                              () => rows[i].extra =
                                  rows[i].done.length - rows[i].planned + 1,
                            );
                          }),
                          onPanelNext: () => _once(() async {
                            _feel();
                            if (i + 1 < rows.length) {
                              _next();
                            } else {
                              unawaited(_leave());
                            }
                          }),
                          onLog: () => _once(() => _logSet(rows[i])),
                          onUndo: () => _once(() {
                            _feel();
                            return _undo(rows[i]);
                          }),
                          onRemove: (s) => _once(() {
                            _feel();
                            return _removeSet(rows[i], s);
                          }),
                          onUpdate: () => _once(() {
                            _feel();
                            return _updateSet(rows[i]);
                          }),
                          onCancel: () => _once(() async {
                            _feel();
                            setState(rows[i].endEdit);
                          }),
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

/// Back, the plan and where you are, the time, and Finish.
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

  /// Back and Finish do the same: it asks before a workout is finished.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    // Capped, so the plan's name keeps some room beside the time and Finish.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.side, 8, Tokens.side, 4),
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    position,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: Tokens.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              elapsed,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 10),
            TextButton(
              key: const Key('finish-button'),
              onPressed: onBack,
              style: Sheen.onButton(
                TextButton.styleFrom(
                  backgroundColor: Tokens.control,
                  foregroundColor: Tokens.text,
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: const StadiumBorder(),
                ),
                Tokens.control,
                999,
              ),
              child: const Text('Finish'),
            ),
          ],
        ),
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
    final part = muscleGroup(widget.current.muscle);
    final shown = [
      for (final e in widget.choices)
        if ((!_sameGroup || muscleGroup(e.muscle) == part) &&
            (q.isEmpty || e.name.toLowerCase().contains(q)))
          e,
    ];
    const side = EdgeInsets.symmetric(horizontal: Tokens.side);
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
                padding: const EdgeInsets.fromLTRB(
                  Tokens.side,
                  20,
                  Tokens.side,
                  12,
                ),
                child: Text(
                  'Swap ${widget.current.name}',
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.875,
                  ),
                ),
              ),
              Padding(
                padding: side,
                child: TextField(
                  key: const Key('swap-search'),
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    hintText: 'Search',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
              SwitchListTile(
                key: const Key('swap-same-group'),
                contentPadding: side,
                title: Text(
                  'Only ${part.toLowerCase()} exercises',
                  style: const TextStyle(fontSize: 15),
                ),
                value: _sameGroup,
                onChanged: (v) => setState(() => _sameGroup = v),
              ),
              SwitchListTile(
                key: const Key('swap-update-plan'),
                contentPadding: side,
                title: const Text(
                  'Also change the plan',
                  style: TextStyle(fontSize: 15),
                ),
                subtitle: Text(
                  'Off: only this workout.',
                  style: TextStyle(fontSize: 14, color: Tokens.muted),
                ),
                value: _updatePlan,
                onChanged: (v) => setState(() => _updatePlan = v),
              ),
              Expanded(
                // The rows' tap ripple needs a surface inside the list.
                child: Material(
                  type: MaterialType.transparency,
                  child: ListView(
                    padding: side,
                    children: [
                      for (final e in shown)
                        SheetRow(
                          e.name,
                          '${muscleInfo(e.name).summary.isEmpty ? e.muscle : muscleInfo(e.name).summary}'
                          ' · ${e.equipment}',
                          key: Key('swap-${e.id}'),
                          onTap: () => Navigator.of(
                            context,
                          ).pop(_SwapPick(e, _updatePlan)),
                        ),
                      if (shown.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One exercise: its name, target and sets, and the panel that logs them.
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
    required this.onPanelNext,
    required this.onAddSet,
    required this.onLog,
    required this.onUndo,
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

  /// Null on the last exercise.
  final String? nextName;
  final VoidCallback onNext;

  /// The main button once every set is logged: next exercise, or finish.
  final VoidCallback onPanelNext;
  final Future<void> Function() onAddSet;
  final Future<void> Function() onLog;
  final Future<void> Function() onUndo;
  final Future<void> Function(_Done) onRemove;
  final Future<void> Function() onUpdate;
  final VoidCallback onCancel;

  @override
  State<_ExercisePage> createState() => _ExercisePageState();
}

class _ExercisePageState extends State<_ExercisePage> {
  _Row get r => widget.row;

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

  /// Runs a button's work, then redraws with what it changed.
  Future<void> _then(Future<void> Function() action) async {
    await action();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height < _shortScreen;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              Tokens.side,
              12,
              Tokens.side,
              12,
            ),
            // The rows are built even when a long name pushes them far down,
            // so the current one can be scrolled to.
            scrollCacheExtent: const ScrollCacheExtent.pixels(2000),
            children: [
              _ExerciseTitle(
                row: r,
                short: short,
                onNote: _editNote,
                onSwap: widget.onSwap,
              ),
              const SizedBox(height: 8),
              _TargetLine(r),
              const SizedBox(height: 10),
              // One column, so that every row exists and the current one can
              // be scrolled into view.
              Column(children: [for (var i = 0; i < r.rowCount; i++) _row(i)]),
            ],
          ),
        ),
        // Always on screen, however long the set list is. Its text grows
        // less on a small phone, so that the rows keep their room.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: short ? 1.15 : 1.4,
          child: _panel(short),
        ),
      ],
    );
  }

  Widget _row(int i) {
    final done = r.done.length;
    final logged = i < done;
    final now = r.editing == null ? i == done : i == r.editing;
    final last = i < r.last.length ? r.last[i] : null;
    final t = r.target;

    final String value;
    var note = last == null
        ? ''
        : 'Last ${fmtSet(last, bodyweight: r.bodyweight)}';
    var noteColor = Tokens.muted;
    if (logged) {
      final set = SetLog(r.done[i].weightKg, r.done[i].reps);
      value = fmtSet(set, bodyweight: r.bodyweight);
      note = '';
      if (last != null) {
        final change = setChange(last, set);
        note = change.direction == Direction.same
            ? 'Same as last time'
            : change.text;
        if (change.direction == Direction.up) noteColor = Tokens.accent;
        if (change.direction == Direction.down) noteColor = Tokens.down;
      }
    } else if (now) {
      value = 'Now';
    } else {
      value = t == null
          ? '—'
          : fmtSet(SetLog(t.weightKg, t.reps), bodyweight: r.bodyweight);
    }

    return _SetRow(
      number: i + 1,
      value: value,
      valueColor: logged
          ? Tokens.text
          : now
          ? Tokens.accent
          : Tokens.muted,
      note: note,
      noteColor: noteColor,
      current: now,
      // The exercise's name stays in view until a set is logged.
      // With all sets logged the panel is taller: the last one stays in view.
      keepInView: now && (r.editing != null || i > 0)
          ? (r.editing != null ? 'edit' : 'now')
          : r.finished && i == r.done.length - 1
          ? 'finished'
          : null,
      // Tap a logged set to edit or delete it.
      onTap: logged ? () => setState(() => r.startEdit(i)) : null,
    );
  }

  Widget _panel(bool short) {
    final editing = r.editing;
    final heading = editing != null
        ? 'Editing set ${editing + 1}'
        : r.finished
        ? (r.done.length == 1
              ? '1 set logged'
              : 'All ${r.done.length} sets logged')
        : 'Set ${r.done.length + 1} of ${r.asked}';
    final gap = SizedBox(height: short ? 6 : 10);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: CustomPaint(
        key: const Key('log-panel'),
        foregroundPainter: Sheen.edge(Tokens.hero, Tokens.panelRadius),
        child: Container(
          padding: EdgeInsets.fromLTRB(18, short ? 10 : 14, 18, short ? 8 : 14),
          decoration: Sheen.decoration(Tokens.hero, Tokens.panelRadius),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: Tokens.onHero),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(heading, style: _panelHeading),
                    if (widget.showRest)
                      Text(
                        widget.rest == null
                            ? 'Rest ready'
                            : 'Rest ${_mmss(widget.rest!)}',
                        style: _panelHeading,
                      ),
                  ],
                ),
                gap,
                if (r.finished)
                  ..._finished(short, gap)
                else
                  ..._inputs(short, gap),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _panelHeading = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// The log button stands out from the panel on every theme.
  Color get _buttonFill =>
      Tokens.contrast(Tokens.bg, Tokens.hero) < 1.5 ? Tokens.accent : Tokens.bg;

  Color get _buttonText =>
      _buttonFill == Tokens.accent ? Tokens.bg : Tokens.text;

  List<Widget> _inputs(bool short, Widget gap) {
    final button = short ? 50.0 : 66.0;
    final number = short ? 40.0 : 58.0;
    final load = fmtLoad(r.weight, bodyweight: r.bodyweight);
    return [
      _Stepper(
        unit: r.bodyweight ? 'extra kg' : 'kg',
        valueKey: const Key('weight-value'),
        value: !r.bodyweight
            ? fmtKg(r.weight)
            : r.weight == 0
            ? 'BW'
            : '+${fmtKg(r.weight)}',
        buttonSize: button,
        numberSize: number,
        upTip: 'Weight up',
        downTip: 'Weight down',
        onType: _typeWeight,
        onUp: () => setState(() => r.weight = roundKg(r.weight + r.step)),
        onDown: () => setState(
          () => r.weight = r.weight > r.step ? roundKg(r.weight - r.step) : 0,
        ),
      ),
      gap,
      _Stepper(
        unit: 'reps',
        valueKey: const Key('reps-value'),
        value: '${r.reps}',
        buttonSize: button,
        numberSize: number,
        upTip: 'Reps up',
        downTip: 'Reps down',
        onUp: () => setState(() => r.reps += 1),
        onDown: () => setState(() {
          if (r.reps > 1) r.reps -= 1;
        }),
      ),
      gap,
      PrimaryButton(
        r.editing == null
            ? 'Log $load × ${r.reps}'
            : 'Update to $load × ${r.reps}',
        () => _then(r.editing == null ? widget.onLog : widget.onUpdate),
        background: _buttonFill,
        foreground: _buttonText,
        height: short ? 50 : 62,
        glossy: true,
      ),
    ];
  }

  List<Widget> _finished(bool short, Widget gap) {
    final sets = [for (final s in r.done) SetLog(s.weightKg, s.reps)];
    final kg = volumeKg(sets);
    // Bodyweight with nothing added has no kilos to count.
    final total = kg == 0
        ? '${sets.fold(0, (sum, s) => sum + s.reps)} reps'
        : '${fmtAmount(kg)} kg moved';
    return [
      Text(
        total,
        key: const Key('panel-total'),
        style: TextStyle(
          fontSize: short ? 32 : 40,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.2,
          height: 1.1,
        ),
      ),
      gap,
      PrimaryButton(
        widget.nextName == null ? 'Finish' : 'Next exercise',
        widget.onPanelNext,
        key: Key(widget.nextName == null ? 'panel-finish' : 'next-exercise'),
        background: _buttonFill,
        foreground: _buttonText,
        height: short ? 50 : 62,
        glossy: true,
      ),
      TextButton(
        key: const Key('add-set'),
        onPressed: () => _then(widget.onAddSet),
        style: _panelText(Tokens.onHero),
        child: const Text('Add a set'),
      ),
    ];
  }

  static ButtonStyle _panelText(Color color) => TextButton.styleFrom(
    foregroundColor: color,
    minimumSize: const Size(44, 44),
    padding: const EdgeInsets.symmetric(horizontal: 4),
  );

  /// Undo and the next exercise, or what to do with the set being edited.
  Widget _footer() {
    final editing = r.editing;
    final Widget? left;
    final Widget? right;
    if (editing != null) {
      left = TextButton(
        onPressed: () => _then(() => widget.onRemove(r.done[editing])),
        style: _panelText(Tokens.onCard(Tokens.coral)),
        child: Text('Delete set ${editing + 1}'),
      );
      right = TextButton(
        onPressed: widget.onCancel,
        style: _panelText(Tokens.onHero),
        child: const Text('Cancel'),
      );
    } else {
      left = r.done.isEmpty
          ? null
          : TextButton(
              key: const Key('undo-set'),
              onPressed: () => _then(widget.onUndo),
              style: _panelText(Tokens.onHero),
              child: const Text('Undo last set'),
            );
      right = widget.nextName == null
          ? null
          : TextButton(
              key: const Key('next-link'),
              onPressed: widget.onNext,
              style: _panelText(Tokens.onHero),
              child: Text(
                'Next: ${widget.nextName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          ?left,
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: right),
          ),
        ],
      ),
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
        decoration: InputDecoration(
          hintText: 'Seat 4, left shoulder pinches...',
          // The dialog has the control colour, so the field is darker.
          fillColor: Tokens.bg,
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

/// The exercise's name, its note and its menu.
class _ExerciseTitle extends StatelessWidget {
  const _ExerciseTitle({
    required this.row,
    required this.short,
    required this.onNote,
    required this.onSwap,
  });

  final _Row row;
  final bool short;
  final VoidCallback onNote;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                row.exercise.name,
                // Already large: grown further, long words would break.
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.15),
                style: TextStyle(
                  fontSize: short ? 30 : 38,
                  fontWeight: FontWeight.w800,
                  letterSpacing: short ? -0.9 : -1.5,
                  height: 1.05,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SquareButton(
              row.note.isEmpty
                  ? Icons.note_add_outlined
                  : Icons.sticky_note_2_outlined,
              row.note.isEmpty ? 'Add note' : 'Edit note',
              onNote,
              key: const Key('note-button'),
            ),
            const SizedBox(width: 8),
            GlassCircle(
              builder: (style) => PopupMenuButton<String>(
                key: const Key('exercise-menu'),
                tooltip: 'More',
                icon: const Icon(Icons.more_horiz),
                style: style,
                onSelected: (_) => onSwap(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'swap',
                    enabled: row.done.isEmpty,
                    child: Text(
                      row.done.isEmpty
                          ? 'Swap exercise'
                          : 'Swap (only before the first set)',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (row.note.isNotEmpty)
          GestureDetector(
            onTap: onNote,
            behavior: HitTestBehavior.opaque,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.centerLeft,
              child: Text(
                row.note,
                key: const Key('note-text'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Tokens.soft,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Target 35×10 on every set".
class _TargetLine extends StatelessWidget {
  const _TargetLine(this.row);

  final _Row row;

  @override
  Widget build(BuildContext context) {
    final t = row.target;
    final style = TextStyle(fontSize: 16, color: Tokens.soft);
    if (t == null) return Text('No history yet', style: style);
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Target '),
          TextSpan(
            text: fmtSet(
              SetLog(t.weightKg, t.reps),
              bodyweight: row.bodyweight,
            ),
            style: TextStyle(fontWeight: FontWeight.w700, color: Tokens.accent),
          ),
          const TextSpan(text: ' on every set'),
        ],
      ),
      key: const Key('target-line'),
      style: style,
    );
  }
}

/// One set: its number, what it is, and how that compares with last time.
class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.number,
    required this.value,
    required this.valueColor,
    required this.note,
    required this.noteColor,
    required this.current,
    required this.keepInView,
    required this.onTap,
  });

  final int number;
  final String value;
  final Color valueColor;
  final String note;
  final Color noteColor;
  final bool current;

  /// Why this row is to be kept in view, or null.
  final String? keepInView;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return _KeepInView(
      reason: keepInView,
      child: GestureDetector(
        key: Key('set-$number-row'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: current ? Tokens.control : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    '$number',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: valueColor,
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.5,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      key: Key('set-$number-value'),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: valueColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    note,
                    key: Key('set-$number-note'),
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 15, color: noteColor),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrolls its list just far enough to show [child], when [reason] is set or
/// changes. Only that list moves, not the pages around it.
class _KeepInView extends StatefulWidget {
  const _KeepInView({required this.reason, required this.child});

  final String? reason;
  final Widget child;

  @override
  State<_KeepInView> createState() => _KeepInViewState();
}

class _KeepInViewState extends State<_KeepInView> {
  @override
  void initState() {
    super.initState();
    if (widget.reason != null) _show();
  }

  @override
  void didUpdateWidget(_KeepInView old) {
    super.didUpdateWidget(old);
    if (widget.reason != null && widget.reason != old.reason) _show();
  }

  void _show() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.of(context).position.ensureVisible(
        context.findRenderObject()!,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A large number between a round − and +.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.unit,
    required this.valueKey,
    required this.value,
    required this.buttonSize,
    required this.numberSize,
    required this.upTip,
    required this.downTip,
    required this.onUp,
    required this.onDown,
    this.onType,
  });

  final String unit;
  final Key valueKey;
  final String value;
  final double buttonSize;
  final double numberSize;
  final String upTip;
  final String downTip;
  final VoidCallback onUp;
  final VoidCallback onDown;

  /// Set when the number can be tapped to type it. It is then underlined.
  final VoidCallback? onType;

  Widget _button(IconData icon, String tip, VoidCallback onPressed) {
    return PressShrink(
      builder: (states) => IconButton(
        tooltip: tip,
        onPressed: () {
          unawaited(HapticFeedback.lightImpact());
          onPressed();
        },
        statesController: states,
        icon: Icon(icon, size: buttonSize * 0.45),
        style: Sheen.onButton(
          IconButton.styleFrom(
            backgroundColor: Tokens.bg,
            foregroundColor: Tokens.accent,
            fixedSize: Size.square(buttonSize),
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
          ),
          Tokens.bg,
          buttonSize / 2,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _button(Icons.remove, downTip, onDown),
        Expanded(
          child: GestureDetector(
            onTap: onType,
            behavior: HitTestBehavior.opaque,
            child: Column(
              children: [
                SizedBox(
                  height: numberSize,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      key: valueKey,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: numberSize,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2,
                        height: 1,
                        decoration: onType == null
                            ? null
                            : TextDecoration.underline,
                        decorationColor: Tokens.onHero.withValues(alpha: 0.35),
                        decorationThickness: 1,
                      ),
                    ),
                  ),
                ),
                Text(
                  unit,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        _button(Icons.add, upTip, onUp),
      ],
    );
  }
}
