import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/file_tools.dart';
import '../data/ready_plans.dart';
import '../logic/format.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'plan_builder_screen.dart';
import 'save_failed.dart';
import 'widgets/primary_button.dart';

/// The plan choice that opens the plan builder instead.
const _own = 'own';

TextStyle get _muted =>
    TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Tokens.muted);

/// About you, your training, your plan.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.startAtPlan = false, this.withPlan = true});

  /// Only the plan step.
  final bool startAtPlan;

  /// False leaves the plan step out, as from Settings.
  final bool withPlan;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _weight = TextEditingController();
  late int _step = widget.startAtPlan ? 2 : 0;
  int _low = 0, _high = 0, _sets = 0, _goal = 0;
  String _plan = readyPlans.first.id;
  String? _ageError, _weightError;
  bool _skipped = false;
  bool _loaded = false;
  bool _busy = false;

  int get _steps => widget.withPlan ? 3 : 2;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await ref.read(prefsProvider.future);
    if (!mounted) return;
    setState(() {
      _name.text = p.name;
      _age.text = p.age == null ? '' : '${p.age}';
      _weight.text = p.weightKg == null ? '' : fmtKg(p.weightKg!);
      _low = p.repsLow;
      _high = p.repsHigh;
      _sets = p.sets;
      _goal = p.weeklyGoal;
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    _weight.dispose();
    super.dispose();
  }

  int? get _ageValue => int.tryParse(_age.text.trim());
  double? get _weightValue =>
      double.tryParse(_weight.text.trim().replaceAll(',', '.'));

  /// Step 1 is left only with an age and weight that are empty or in range.
  void _nextFromYou() {
    final age = _ageValue;
    final weight = _weightValue;
    final ageOk =
        _age.text.trim().isEmpty || (age != null && age >= 13 && age <= 99);
    final weightOk =
        _weight.text.trim().isEmpty ||
        (weight != null && weight >= 30 && weight <= 250);
    setState(() {
      _ageError = ageOk ? null : '13 to 99';
      _weightError = weightOk ? null : '30 to 250';
      if (ageOk && weightOk) {
        _skipped = false;
        _step = 1;
      }
    });
    if (ageOk && weightOk) FocusScope.of(context).unfocus();
  }

  void _skip() {
    FocusScope.of(context).unfocus();
    setState(() {
      _skipped = true;
      _step = 2;
    });
  }

  void _back() => setState(() => _step = _skipped ? 0 : _step - 1);

  /// The answers of steps 1 and 2. Nothing when they were not asked.
  Future<void> _saveAnswers() async {
    if (widget.startAtPlan || _skipped) return;
    final prefs = ref.read(prefsProvider.notifier);
    await prefs.saveProfile(
      name: _name.text.trim(),
      age: _ageValue,
      weightKg: _weightValue,
    );
    await prefs.saveTraining(
      repsLow: _low,
      repsHigh: _high,
      sets: _sets,
      weeklyGoal: _goal,
    );
  }

  Future<void> _makePlans(ReadyPlan ready) async {
    final db = await ref.read(databaseProvider.future);
    final ids = {for (final e in await db.catalogue()) e.name: e.id};
    await db.transaction(() async {
      final days = <int>[
        for (final d in ready.days.entries)
          await db.createPlan(d.key, [for (final n in d.value) ids[n]!]),
      ];
      if (!ready.split) return;
      // Deleting every plan leaves its split behind, with nothing but rest
      // days: use it. Names are unique, so one that still has plans keeps its
      // name and the new split gets a number.
      final splits = {for (final s in await db.allSplits()) s.name: s.id};
      var name = ready.name;
      int? unused;
      for (var n = 2; splits[name] != null; n++) {
        final id = splits[name]!;
        if ((await db.daysOfSplit(id)).every((d) => d == null)) {
          unused = id;
          break;
        }
        name = '${ready.name} $n';
      }
      final split = await db.saveSplit(id: unused, name: name, days: days);
      await db.setActiveSplit(split);
    });
  }

  /// The last button: saves, makes the plan and leaves.
  Future<void> _finish() async {
    if (_busy) return;
    _busy = true;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final tools = ref.read(fileToolsProvider);
    // Outlives this screen, which may be gone when the plan builder closes.
    final container = ProviderScope.containerOf(context);
    final prefs = ref.read(prefsProvider.notifier);
    void refresh() => container
      ..invalidate(plansProvider)
      ..invalidate(splitsProvider)
      ..invalidate(todayStatsProvider);
    try {
      await _saveAnswers();
      if (!widget.withPlan) {
        navigator.pop();
        return;
      }
      final pushed = navigator.canPop();
      if (_plan != _own) {
        await _makePlans(readyPlans.firstWhere((p) => p.id == _plan));
      }
      refresh();
      // As the first screen, the app takes its place once this is saved.
      await prefs.finishSetup();
      if (_plan == _own) {
        final builder = MaterialPageRoute<void>(
          builder: (_) => const PlanBuilderScreen(),
        );
        await (pushed
            ? navigator.pushReplacement(builder)
            : navigator.push(builder));
        refresh();
      } else if (pushed) {
        navigator.pop();
      }
    } catch (e, stack) {
      _busy = false;
      await saveFailed(messenger, tools, e, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: !_loaded
            ? const SizedBox.shrink()
            : CustomScrollView(
                key: ValueKey(_step),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: switch (_step) {
                          0 => _you(),
                          1 => _training(),
                          _ => _plans(),
                        },
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// "Step 2 of 3", with the way back, and the title.
  List<Widget> _head(String title) {
    final canPop = Navigator.of(context).canPop();
    // A step back, or out of a screen that was opened over another.
    final VoidCallback? back = _step > 0 && !widget.startAtPlan
        ? _back
        : canPop
        ? () => Navigator.of(context).pop()
        : null;
    return [
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            if (back != null) ...[
              TextButton(
                key: const Key('setup-back'),
                onPressed: back,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: EdgeInsets.zero,
                  foregroundColor: Tokens.text,
                ),
                child: const Text('Back'),
              ),
              const SizedBox(width: 12),
            ],
            if (!widget.startAtPlan)
              Flexible(
                child: Text(
                  'Step ${_step + 1} of $_steps',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Tokens.accent,
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Text(
        title,
        style: const TextStyle(
          fontSize: 40,
          fontWeight: FontWeight.w800,
          height: 1.05,
        ),
      ),
      const SizedBox(height: 18),
    ];
  }

  List<Widget> _you() => [
    ..._head('What should we call you?'),
    _field(
      'setup-name',
      'Name',
      _name,
      capitalization: TextCapitalization.words,
      formatters: [LengthLimitingTextInputFormatter(20)],
    ),
    const SizedBox(height: 16),
    Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: _field(
            'setup-age',
            'Age (optional)',
            _age,
            error: _ageError,
            type: TextInputType.number,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _field(
            'setup-weight',
            'Weight, kg (optional)',
            _weight,
            error: _weightError,
            type: const TextInputType.numberWithOptions(decimal: true),
          ),
        ),
      ],
    ),
    const SizedBox(height: 14),
    Text('Saved on this phone only.', style: _muted),
    const Spacer(),
    const SizedBox(height: 20),
    PrimaryButton('Next', _nextFromYou, key: const Key('setup-next')),
    if (widget.withPlan) ...[
      const SizedBox(height: 6),
      TextButton(
        key: const Key('setup-skip'),
        onPressed: _skip,
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          foregroundColor: Tokens.muted,
        ),
        child: const Text('Skip'),
      ),
    ],
  ];

  Widget _field(
    String key,
    String label,
    TextEditingController controller, {
    String? error,
    TextInputType? type,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? formatters,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: _muted),
      const SizedBox(height: 8),
      TextField(
        key: Key(key),
        controller: controller,
        keyboardType: type,
        textCapitalization: capitalization,
        inputFormatters: formatters,
        decoration: InputDecoration(errorText: error),
      ),
    ],
  );

  List<Widget> _training() => [
    ..._head('Your training'),
    _stepper(
      'reps-low',
      'Lowest reps',
      'A good set starts here',
      _low,
      1,
      _high,
      (v) => _low = v,
    ),
    _stepper(
      'reps-high',
      'Top reps',
      'Reach it, then add weight',
      _high,
      _low,
      30,
      (v) => _high = v,
    ),
    _stepper('sets', 'Sets', 'Per exercise', _sets, 1, 8, (v) => _sets = v),
    _stepper('goal', 'Workouts', 'Per week', _goal, 2, 7, (v) => _goal = v),
    _card(
      Text(
        'Do $_sets ${_sets == 1 ? 'set' : 'sets'} of $_high and the weight '
        'goes up. Then you start again at $_low.',
        key: const Key('setup-rule'),
        style: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w800,
          height: 1.3,
          color: Tokens.onHero,
        ),
      ),
    ),
    const Spacer(),
    const SizedBox(height: 20),
    PrimaryButton(
      widget.withPlan ? 'Next' : 'Save',
      widget.withPlan ? () => setState(() => _step = 2) : _finish,
      key: const Key('setup-next2'),
    ),
  ];

  Widget _stepper(
    String key,
    String title,
    String caption,
    int value,
    int min,
    int max,
    ValueChanged<int> set,
  ) {
    Widget button(String suffix, IconData icon, String label, int to) =>
        IconButton(
          key: Key('$key-$suffix'),
          tooltip: '$label ${title.toLowerCase()}',
          onPressed: to < min || to > max
              ? null
              : () => setState(() => set(to)),
          style: IconButton.styleFrom(
            minimumSize: const Size(44, 44),
            backgroundColor: Tokens.bg,
            foregroundColor: Tokens.accent,
          ),
          icon: Icon(icon),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        color: Tokens.control,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(caption, style: _muted),
              ],
            ),
          ),
          button('minus', Icons.remove, 'Less', value - 1),
          SizedBox(
            width: 40,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$value',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          button('plus', Icons.add, 'More', value + 1),
        ],
      ),
    );
  }

  Widget _card(Widget child) => Container(
    margin: const EdgeInsets.only(top: 4),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    decoration: BoxDecoration(
      color: Tokens.hero,
      borderRadius: BorderRadius.circular(22),
    ),
    child: child,
  );

  List<Widget> _plans() {
    final picked = readyPlans.where((p) => p.id == _plan).firstOrNull;
    return [
      ..._head('Pick your plan'),
      for (final p in readyPlans) _choice(p.id, p.name, p.caption),
      _choice(_own, 'I will build my own', 'Choose every exercise yourself'),
      if (picked != null)
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, d) in picked.days.entries.indexed) ...[
                if (i > 0) const SizedBox(height: 8),
                Text(
                  d.key,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Tokens.onHero,
                  ),
                ),
                Text(
                  d.value.join(', '),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Tokens.onHero,
                  ),
                ),
              ],
            ],
          ),
        ),
      const Spacer(),
      const SizedBox(height: 20),
      PrimaryButton(
        _plan == _own ? 'Build my plan' : 'Start training',
        _finish,
        key: const Key('setup-start'),
      ),
    ];
  }

  Widget _choice(String id, String title, String caption) {
    final on = _plan == id;
    final round = BorderRadius.circular(18);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: on,
        button: true,
        child: InkWell(
          key: Key('plan-$id'),
          borderRadius: round,
          onTap: () => setState(() => _plan = id),
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Tokens.control,
              borderRadius: round,
              border: Border.all(
                color: on ? Tokens.accent : Tokens.control,
                width: 2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(caption, style: _muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
