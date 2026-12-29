import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auto_backup.dart';
import '../data/file_tools.dart';
import '../data/muscles.dart';
import '../logic/plan_tabs.dart';
import '../data/screen_awake.dart';
import '../db/database.dart';
import '../logic/format.dart';
import '../logic/suggestion.dart';
import '../logic/workout_summary.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'finished_screen.dart';
import 'save_failed.dart';
import 'widgets/display.dart';
import 'widgets/glass.dart';
import 'widgets/panel_page.dart';
import 'widgets/primary_button.dart';
import 'widgets/round_back_button.dart';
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
       sets = prefs.sets;

  /// Sets per exercise, from setup.
  final int sets;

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

  /// Last time's set for the one being done now, or its final one. Only when
  /// [last] is not empty.
  SetLog get lastForCurrent =>
      last[done.length < last.length ? done.length : last.length - 1];

  /// For these the weight is the extra weight on top of the body.
  bool get bodyweight => exercise.equipment == 'Bodyweight';

  /// Rows in the table: at least the sets of the rule, as many as last
  /// time, and always one for the set being done.
  int get rowCount {
    var n = sets;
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

/// Below this height the target number is drawn smaller, so that the set rows
/// still show under it.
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
    var start = rows.indexWhere((r) => r.done.length < prefs.sets);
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
        // The header's colour runs up behind the status bar.
        body: ColoredBox(
          color: Tokens.top,
          child: SafeArea(
            bottom: false,
            child: ColoredBox(
              color: Tokens.bg,
              child: SafeArea(
                top: false,
                child: rows == null
                    ? const Center(child: CircularProgressIndicator())
                    : Column(
                        children: [
                          _Header(
                            plan: _planName,
                            position:
                                'Exercise ${_page + 1} of ${rows.length}',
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
                                    ref.watch(prefsProvider).value?.restTimer ??
                                    true,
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
                                onUpdate: () =>
                                    _once(() => _updateSet(rows[i])),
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
    return ColoredBox(
      color: Tokens.top,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.side, 8, Tokens.side, 4),
        child: Row(
          children: [
            RoundBackButton(onPressed: onBack),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    position,
                    style: TextStyle(fontSize: 14, color: Tokens.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              elapsed,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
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
    final short = MediaQuery.sizeOf(context).height < _shortScreen;
    return Column(
      children: [
        Expanded(
          child: PanelPage(
            padStatusBar: false,
            bottomInset: 8,
            // The rows are built even when a long name pushes them far down,
            // so the current one can be scrolled to.
            cache: 2000,
            top: _ExerciseTitle(
              row: r,
              onNote: _editNote,
              onSwap: widget.onSwap,
            ),
            hero: _TargetHero(
              row: r,
              size: short ? 56 : 80,
              onSame: r.last.isEmpty || r.editing != null
                  ? null
                  : () => setState(() {
                      r.weight = r.lastForCurrent.weightKg;
                      r.reps = r.lastForCurrent.reps;
                    }),
            ),
            sheet: [
              // One column, so that every row exists and the current one can
              // be scrolled into view.
              Column(
                children: [
                  for (var i = 0; i < r.rowCount; i++)
                    _SetRow(
                      number: i + 1,
                      previous: i < r.last.length
                          ? 'Last ${fmtSet(r.last[i], bodyweight: r.bodyweight)}'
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
                      // The exercise's name stays in view until a set is
                      // logged.
                      keepInView:
                          (i == r.editing ||
                              (r.editing == null && i == current && i > 0)),
                      // Tap a logged set to edit or delete it.
                      onTap: i < current
                          ? () => setState(() => r.startEdit(i))
                          : null,
                    ),
                ],
              ),
              if (r.done.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    r.editing == null
                        ? 'Tap a logged set to edit or delete it'
                        : 'Editing set ${r.editing! + 1}',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Tokens.muted),
                  ),
                ),
            ],
          ),
        ),
        // Always on screen, however long the set table is.
        Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.side, 4, Tokens.side, 12),
          child: Column(
            children: [
              _RestRow(
                showRest: widget.showRest,
                rest: widget.rest,
                nextName: widget.nextName,
                onPressed: widget.nextName == null
                    ? widget.onFinish
                    : widget.onNext,
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Stepper(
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
                    child: _Stepper(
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
              PrimaryButton(
                r.editing == null
                    ? 'Log set ${r.done.length + 1}'
                    : 'Update set ${r.editing! + 1}',
                () async {
                  if (r.editing == null) {
                    await widget.onLog();
                  } else {
                    await widget.onUpdate();
                  }
                  if (mounted) setState(() {});
                },
              ),
              if (r.editing != null) ...[
                const SizedBox(height: 4),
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
                          minimumSize: const Size(44, 44),
                        ),
                        child: Text('Delete set ${r.editing! + 1}'),
                      ),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: widget.onCancel,
                        style: TextButton.styleFrom(
                          foregroundColor: Tokens.text,
                          minimumSize: const Size(44, 44),
                        ),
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

/// The exercise's name, what it uses, its note and its menu.
class _ExerciseTitle extends StatelessWidget {
  const _ExerciseTitle({
    required this.row,
    required this.onNote,
    required this.onSwap,
  });

  final _Row row;
  final VoidCallback onNote;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    final muscles = muscleInfo(row.exercise.name).summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          row.exercise.name,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.7,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                '${row.exercise.equipment} · '
                '${(muscles.isEmpty ? row.exercise.muscle : muscles).toLowerCase()}',
                style: TextStyle(fontSize: 14, color: Tokens.muted),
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

/// Today's target in large figures, with last time's sets below it.
class _TargetHero extends StatelessWidget {
  const _TargetHero({
    required this.row,
    required this.size,
    required this.onSame,
  });

  final _Row row;
  final double size;

  /// Puts last time's numbers for this set into the steppers. Null hides it.
  final VoidCallback? onSame;

  static TextStyle get _caption => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: Tokens.heroAccent,
  );

  @override
  Widget build(BuildContext context) {
    final t = row.target;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text('Target, kg × reps', style: _caption),
            if (onSame != null)
              TextButton(
                key: const Key('same-as-last'),
                onPressed: onSame,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Use last: '
                  '${fmtSet(row.lastForCurrent, bodyweight: row.bodyweight)}',
                ),
              ),
          ],
        ),
        Display(
          t == null
              ? 'New'
              : fmtSet(
                  SetLog(t.weightKg, t.reps),
                  bodyweight: row.bodyweight,
                ),
          size,
          color: Tokens.heroAccent,
          textKey: const Key('target-value'),
        ),
        const SizedBox(height: 4),
        if (row.last.isEmpty)
          Text('No history yet', style: _caption)
        else ...[
          Text('Last time', style: _caption),
          // On its own line: sets at different weights make a long text.
          Text(
            fmtSets(row.last, bodyweight: row.bodyweight),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ],
      ],
    );
  }
}

/// The rest count on the left, Next or Finish on the right.
class _RestRow extends StatelessWidget {
  const _RestRow({
    required this.showRest,
    required this.rest,
    required this.nextName,
    required this.onPressed,
  });

  final bool showRest;
  final int? rest;
  final String? nextName;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (showRest) ...[
          Icon(Icons.timer_outlined, size: 18, color: Tokens.muted),
          const SizedBox(width: 8),
          Text(
            rest == null ? 'Rest ready' : 'Rest ${_mmss(rest!)}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                foregroundColor: Tokens.text,
                minimumSize: const Size(44, 44),
              ),
              child: Text(
                nextName == null ? 'Finish' : 'Next: $nextName',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
              ),
            ),
          ),
        ),
      ],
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
    required this.keepInView,
    required this.onTap,
  });

  final int number;
  final String previous;
  final String kg;
  final String reps;
  final _RowState state;
  final bool keepInView;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colour = state == _RowState.later ? Tokens.muted : Tokens.text;
    final isCurrent = state == _RowState.current;
    final value = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.5,
      color: colour,
    );
    return _KeepInView(
      on: keepInView,
      child: GestureDetector(
        key: Key('set-$number-row'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isCurrent ? Tokens.control : null,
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
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: colour,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    previous,
                    style: TextStyle(fontSize: 14, color: Tokens.muted),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.5,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(kg, key: Key('set-$number-kg'), style: value),
                        Text('×', style: value),
                        Text(reps, key: Key('set-$number-reps'), style: value),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _TickBox(state),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TickBox extends StatelessWidget {
  const _TickBox(this.state);

  final _RowState state;

  @override
  Widget build(BuildContext context) {
    final done = state == _RowState.done;
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: done ? Tokens.accent : null,
        borderRadius: BorderRadius.circular(9),
        border: done
            ? null
            : Border.all(
                color: state == _RowState.current
                    ? Tokens.accent
                    : Tokens.muted,
                width: 2,
              ),
      ),
      child: done
          ? Icon(Icons.check, size: 18, color: Tokens.bg)
          : null,
    );
  }
}

/// Scrolls its list just far enough to show [child], when [on] becomes true.
/// Only that list moves, not the pages around it.
class _KeepInView extends StatefulWidget {
  const _KeepInView({required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  State<_KeepInView> createState() => _KeepInViewState();
}

class _KeepInViewState extends State<_KeepInView> {
  @override
  void initState() {
    super.initState();
    if (widget.on) _show();
  }

  @override
  void didUpdateWidget(_KeepInView old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on) _show();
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

class _Stepper extends StatelessWidget {
  const _Stepper({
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
    return Column(
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: Tokens.muted),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            SquareButton(Icons.remove, downTip, onDown),
            Expanded(
              child: GestureDetector(
                onTap: onType,
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  height: 44,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      key: valueKey,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        decoration: onType == null
                            ? null
                            : TextDecoration.underline,
                        decorationColor: Tokens.accent,
                        decorationThickness: 2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SquareButton(Icons.add, upTip, onUp),
          ],
        ),
      ],
    );
  }
}
