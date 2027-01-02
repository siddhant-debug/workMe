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
import 'widgets/round_back_button.dart';
import 'widgets/section_head.dart';
import 'widgets/sheen.dart';

/// The plan choice that opens the plan builder instead.
const _own = 'own';

/// The ready plans in the order shown, with their names on the cards. The
/// names of the plans they make stay those of [readyPlans].
const _cards = [
  ('fb', 'Full body', 'One day, every time'),
  ('ppl', 'Push Pull Legs', '3 to 6 days a week'),
  ('ul', 'Upper Lower', '4 to 5 days a week'),
  (_own, 'Build my own', 'Any days, any exercises'),
];

const _howItWorks = [
  ('Log your sets', 'Weight and reps, one tap each'),
  ('Get a target', 'Worked out from what you did last time'),
  ('Beat it', 'One more rep, or a little more weight'),
];

/// The margin of the cards. Text sits [_indent] further in.
const _side = 12.0;
const _indent = 10.0;
const _cardRadius = 28.0;

TextStyle get _muted =>
    TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Tokens.muted);

/// A new user picks a plan, then says who they are and how they train.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({
    super.key,
    this.startAtPlan = false,
    this.withPlan = true,
  });

  /// Only the plan step.
  final bool startAtPlan;

  /// False leaves the plan step out, as from Settings.
  final bool withPlan;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

/// The three screens, in order.
enum _Step { plan, you, training }

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _weight = TextEditingController();
  late _Step _step = widget.withPlan ? _Step.plan : _Step.you;
  int _low = 0, _high = 0, _sets = 0, _goal = 0;
  String _plan = _cards.first.$1;
  String? _ageError, _weightError;
  bool _skipped = false;
  bool _loaded = false;
  bool _busy = false;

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

  /// A plan card: the choice is the answer, there is no button to confirm it.
  void _pick(String id) {
    _plan = id;
    if (widget.startAtPlan) {
      _finish();
    } else {
      setState(() => _step = _Step.you);
    }
  }

  /// About you is left only with an age and weight that are empty or in range.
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
        _step = _Step.training;
      }
    });
    if (ageOk && weightOk) FocusScope.of(context).unfocus();
  }

  /// Ends setup here, with the defaults.
  void _skip() {
    FocusScope.of(context).unfocus();
    _skipped = true;
    _finish();
  }

  /// The answers of the two question screens. Nothing when they were not
  /// asked.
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

  /// Saves, makes the plan and leaves.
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
                      padding: const EdgeInsets.fromLTRB(_side, 12, _side, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: switch (_step) {
                          _Step.plan => _plans(),
                          _Step.you => _you(),
                          _Step.training => _training(),
                        },
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _indented(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _indent),
    child: child,
  );

  /// Back to the screen before, or out of one opened over another.
  Widget? _backButton() {
    final VoidCallback? back = switch (_step) {
      _Step.training => () => setState(() => _step = _Step.you),
      _Step.you when widget.withPlan => () => setState(
        () => _step = _Step.plan,
      ),
      _ when Navigator.of(context).canPop() => () => Navigator.of(
        context,
      ).pop(),
      _ => null,
    };
    if (back == null) return null;
    return Align(
      alignment: Alignment.centerLeft,
      child: RoundBackButton(key: const Key('setup-back'), onPressed: back),
    );
  }

  /// The way back, "Step 1 of 2" and the title of a question screen.
  List<Widget> _head(int number, String title) {
    return [
      _backButton() ?? const SizedBox(height: 44),
      const SizedBox(height: 12),
      _indented(
        Text(
          'Step $number of 2',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Tokens.accent,
          ),
        ),
      ),
      const SizedBox(height: 6),
      _indented(_title(title, 44)),
      const SizedBox(height: 18),
    ];
  }

  /// A large heading. It grows less with the text size than the rest.
  Widget _title(String text, double size) => Text(
    text,
    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
    style: TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.035 * size,
      height: 1,
    ),
  );

  List<Widget> _you() => [
    ..._head(1, 'What should we call you?'),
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
        const SizedBox(width: 8),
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
    const SizedBox(height: 12),
    _indented(Text('Saved on this phone only.', style: _muted)),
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
  }) {
    OutlineInputBorder border(BorderSide side) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(22),
      borderSide: side,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 6),
          child: Text(label, style: _muted),
        ),
        TextField(
          key: Key(key),
          controller: controller,
          keyboardType: type,
          textCapitalization: capitalization,
          inputFormatters: formatters,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            errorText: error,
            contentPadding: const EdgeInsets.all(18),
            border: border(BorderSide.none),
            enabledBorder: border(BorderSide.none),
            focusedBorder: border(BorderSide(color: Tokens.accent, width: 1.5)),
          ),
        ),
      ],
    );
  }

  List<Widget> _training() => [
    ..._head(2, 'Your training'),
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
    Sheen(
      color: Tokens.hero,
      radius: _cardRadius,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
          'Do $_sets ${_sets == 1 ? 'set' : 'sets'} of $_high and the weight '
          'goes up. Then you start again at $_low.',
          key: const Key('setup-rule'),
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            height: 1.3,
            color: Tokens.onHero,
          ),
        ),
      ),
    ),
    const Spacer(),
    const SizedBox(height: 20),
    PrimaryButton(
      !widget.withPlan
          ? 'Save'
          : _plan == _own
          ? 'Build my plan'
          : 'Start training',
      _finish,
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
            minimumSize: const Size(48, 48),
            backgroundColor: Tokens.bg,
            foregroundColor: Tokens.text,
          ),
          icon: Icon(icon),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Sheen(
        color: Tokens.control,
        radius: _cardRadius,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      caption,
                      style: _muted.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              button('minus', Icons.remove, 'Less', value - 1),
              SizedBox(
                width: 44,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$value',
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              button('plus', Icons.add, 'More', value + 1),
            ],
          ),
        ),
      ),
    );
  }

  /// The welcome with the plans. From inside the app it is only the plans.
  List<Widget> _plans() {
    final back = _backButton();
    final welcome = !widget.startAtPlan;
    return [
      if (back != null) ...[back, const SizedBox(height: 12)],
      if (welcome) ...[
        _indented(
          Row(
            children: [
              Icon(Icons.add_rounded, size: 30, color: Tokens.accent),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Welcome to PlusOne',
                  style: _muted.copyWith(fontSize: 16),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _indented(_title('Beat last\ntime.', 68)),
        const SizedBox(height: 18),
        _indented(Text('Pick your weekly split', style: _muted)),
      ] else
        _indented(_title('Pick your plan', 44)),
      const SizedBox(height: 10),
      for (final (i, card) in _cards.indexed) _choice(i, card),
      if (welcome) ...[
        const SizedBox(height: 14),
        _indented(const SectionHead('How it works')),
        for (final (i, step) in _howItWorks.indexed) _how(i, step),
        const SizedBox(height: 14),
        _indented(
          Text(
            'No account, no ads. Your workouts stay on this phone.',
            style: _muted.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ];
  }

  /// The first card stands out most, the next less, the rest not at all.
  Widget _choice(int index, (String, String, String) card) {
    final (id, title, caption) = card;
    final (fill, ink) = switch (index) {
      0 => (Tokens.accent, Tokens.bg),
      1 => (Tokens.hero, Tokens.onHero),
      _ => (Tokens.control, Tokens.text),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        child: GestureDetector(
          key: Key('plan-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _pick(id),
          child: Sheen(
            color: fill,
            radius: _cardRadius,
            child: Container(
              constraints: const BoxConstraints(minHeight: 76),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            color: ink,
                          ),
                        ),
                        Text(
                          caption,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _how(int index, (String, String) step) => _indented(
    Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Tokens.line, width: 1.5)),
      ),
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Tokens.control,
              shape: BoxShape.circle,
            ),
            child: Text(
              '${index + 1}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: Tokens.accent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.$1,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  step.$2,
                  style: _muted.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
