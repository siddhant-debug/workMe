import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logic/week_plan.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'muscle_views.dart';
import 'plan_builder_screen.dart';
import 'session_screen.dart';
import 'split_builder_screen.dart';
import 'split_tab.dart';
import 'widgets/display.dart';
import 'widgets/glass.dart';
import 'widgets/primary_button.dart';
import 'widgets/segments.dart';
import 'widgets/sheen.dart';
import 'widgets/swipe_tabs.dart';
import 'workout_screen.dart';
import 'workout_week.dart';

enum _Tab {
  week('This week'),
  plans('Plans'),
  splits('Splits');

  const _Tab(this.label);
  final String label;
}

TextStyle get _muted => TextStyle(
  fontSize: 14,
  fontWeight: FontWeight.w500,
  color: Tokens.muted,
);

/// The Workout tab: this week of the split, the plans and the splits.
class PlansView extends ConsumerStatefulWidget {
  const PlansView({super.key});

  @override
  ConsumerState<PlansView> createState() => _PlansViewState();
}

class _PlansViewState extends ConsumerState<PlansView> {
  var _tab = _Tab.week;

  void _changed() => ref
    ..invalidate(plansProvider)
    ..invalidate(splitsProvider)
    ..invalidate(historyProvider)
    ..invalidate(todayStatsProvider);

  Future<void> _push(Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    // Sessions and plans may have changed.
    if (mounted) _changed();
  }

  Future<bool> _ask(String name, String kept, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Delete $name?'),
          content: Text(kept),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deletePlan(PlanSummary s) async {
    const kept = 'Sessions you already logged are kept.';
    if (!await _ask(s.plan.name, kept, 'Delete plan')) return;
    final db = await ref.read(databaseProvider.future);
    await db.deletePlan(s.plan.id);
    _changed();
  }

  Future<void> _deleteSplit(SplitSummary s) async {
    const kept = 'Your plans and sessions are kept.';
    if (!await _ask(s.split.name, kept, 'Delete split')) return;
    final db = await ref.read(databaseProvider.future);
    await db.deleteSplit(s.split.id);
    _changed();
  }

  Future<void> _follow(SplitSummary s) async {
    final db = await ref.read(databaseProvider.future);
    await db.setActiveSplit(s.split.id);
    _changed();
  }

  void _editSplit(List<PlanSummary> plans, SplitSummary? editing) => _push(
    SplitBuilderScreen(
      plans: [for (final s in plans) s.plan],
      editing: editing,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final plans = ref.watch(plansProvider);
    return plans.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load plans: $e')),
      data: _page,
    );
  }

  Widget _page(List<PlanSummary> plans) {
    final page = SafeArea(
      bottom: false,
      child: ListView(
        // Clear of the floating tab bar.
        padding: const EdgeInsets.only(top: 12, bottom: 120),
        children: [
          _side(
            Row(
              children: [
                const Expanded(child: Display('Workout', 40)),
                const SizedBox(width: 12),
                GlassCircle(
                  builder: (style) => IconButton(
                    tooltip: 'Muscle guide',
                    icon: const Icon(Icons.accessibility_new),
                    style: style,
                    onPressed: () => _push(const MuscleGuideScreen()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Splits are made of plans, so without a plan there is one thing to
          // do.
          if (plans.isEmpty) ...[
            _newPlan(),
            const SizedBox(height: 16),
            _side(Text('Build one from the exercise catalogue.', style: _muted)),
          ] else ...[
            _side(
              Segments<_Tab>(
                values: _Tab.values,
                selected: _tab,
                label: (t) => t.label,
                keyOf: (t) => Key('workout-tab-${t.name}'),
                glossy: true,
                onSelect: (t) => setState(() => _tab = t),
              ),
            ),
            const SizedBox(height: 18),
            ..._body(plans),
          ],
        ],
      ),
    );
    if (plans.isEmpty) return page;
    // SwipeTabs takes plan tabs: the first tab has no id, the rest their place.
    return SwipeTabs(
      [
        for (final t in _Tab.values.skip(1))
          (planId: t.index, name: t.label, exerciseIds: const []),
      ],
      selected: _tab == _Tab.week ? null : _tab.index,
      onSelect: (i) => setState(() => _tab = _Tab.values[i ?? 0]),
      child: page,
    );
  }

  /// A spinner, or the error when the data will not come.
  List<Widget> _waiting(AsyncValue<Object?> value) => [
    Center(
      child: value.hasError
          ? Text('Could not load: ${value.error}')
          : const CircularProgressIndicator(),
    ),
  ];

  List<Widget> _body(List<PlanSummary> plans) {
    final loaded = ref.watch(splitsProvider);
    final splits = loaded.value;
    if (splits == null) return _waiting(loaded);
    final followed = splits.where((s) => s.split.isActive).firstOrNull;
    return switch (_tab) {
      _Tab.week => _week(plans, followed),
      _Tab.plans => _planTab(plans, followed),
      _Tab.splits => _splitTab(plans, splits, followed),
    };
  }

  List<Widget> _week(List<PlanSummary> plans, SplitSummary? followed) {
    if (followed == null) {
      return [
        _side(const Display('Pick a split', 36)),
        const SizedBox(height: 8),
        _side(
          Text('A split puts your plans in order for a week.', style: _muted),
        ),
        const SizedBox(height: 16),
        _side(
          PrimaryButton(
            'Go to Splits',
            () => setState(() => _tab = _Tab.splits),
            glossy: true,
          ),
        ),
      ];
    }
    final loaded = ref.watch(historyProvider);
    final history = loaded.value;
    if (history == null) return _waiting(loaded);
    final stats = ref.watch(todayStatsProvider).value;
    return [
      WorkoutWeek(
        split: followed,
        plans: plans,
        history: history,
        now: ref.watch(clockProvider)(),
        done: stats?.sessionsThisWeek,
        goal: stats?.goal,
        onStart: (planId) => _push(WorkoutScreen(planId: planId)),
        onOpen: (id) => _push(SessionScreen(sessionId: id)),
      ),
    ];
  }

  List<Widget> _planTab(List<PlanSummary> plans, SplitSummary? followed) {
    final now = ref.watch(clockProvider)();
    final ids = followed?.days.nonNulls.toSet() ?? const <int>{};
    final inSplit = [
      for (final p in plans)
        if (ids.contains(p.plan.id)) p,
    ];
    final rest = [
      for (final p in plans)
        if (!ids.contains(p.plan.id)) p,
    ];
    return [
      _newPlan(),
      if (followed == null)
        ..._group('Your plans', rest, now)
      else ...[
        ..._group('In your split', inSplit, now),
        ..._group('Not in your split', rest, now),
      ],
    ];
  }

  List<Widget> _group(String title, List<PlanSummary> plans, DateTime now) {
    if (plans.isEmpty) return const [];
    return [
      const SizedBox(height: 20),
      _heading(title, plans.length == 1 ? '1 plan' : '${plans.length} plans'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Sheen(
          color: Tokens.control,
          radius: 24,
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, p) in plans.indexed) ...[
                  if (i > 0) Divider(height: 1, color: Tokens.line),
                  _planRow(p, now),
                ],
              ],
            ),
          ),
        ),
      ),
    ];
  }

  /// One plan. Tapping it or its play button starts it.
  Widget _planRow(PlanSummary s, DateTime now) {
    final name = s.plan.name;
    void start() => _push(WorkoutScreen(planId: s.plan.id));
    return InkWell(
      key: Key('plan-${s.plan.id}'),
      onTap: start,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${s.count == 1 ? '1 exercise' : '${s.count} exercises'}'
                    ' · ${trainedWhen(s.lastTrained, now)}',
                    style: _muted,
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Options for $name',
              icon: const Icon(Icons.more_horiz),
              onSelected: (v) => v == 'edit'
                  ? _push(PlanBuilderScreen(editing: s.plan))
                  : _deletePlan(s),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
            IconButton(
              tooltip: 'Start $name',
              onPressed: start,
              style: IconButton.styleFrom(
                backgroundColor: Tokens.accent,
                foregroundColor: Tokens.bg,
                fixedSize: const Size(44, 44),
                shape: const CircleBorder(),
              ),
              icon: const Icon(Icons.play_arrow),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _splitTab(
    List<PlanSummary> plans,
    List<SplitSummary> splits,
    SplitSummary? followed,
  ) {
    final others = [
      for (final s in splits)
        if (!s.split.isActive) s,
    ];
    Widget card(SplitSummary s) => SplitCard(
      key: ValueKey(s.split.id),
      split: s,
      onFollow: () => _follow(s),
      onEdit: () => _editSplit(plans, s),
      onDelete: () => _deleteSplit(s),
    );
    return [
      _newCard(
        const Key('new-split'),
        'New split',
        'Put your plans in order for a week',
        () => _editSplit(plans, null),
      ),
      if (followed != null) ...[
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: card(followed),
        ),
      ],
      if (others.isNotEmpty) ...[
        const SizedBox(height: 20),
        _heading(
          followed == null ? 'Your splits' : 'Other splits',
          others.length == 1 ? '1 split' : '${others.length} splits',
        ),
        for (final s in others)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: card(s),
          ),
      ],
    ];
  }

  Widget _side(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
    child: child,
  );

  Widget _heading(String title, String count) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
        Text(count, style: _muted),
      ],
    ),
  );

  Widget _newPlan() => _newCard(
    const Key('new-plan'),
    'New plan',
    'Pick the exercises for one workout',
    () => _push(const PlanBuilderScreen()),
  );

  Widget _newCard(Key key, String title, String note, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Sheen(
        color: Tokens.control,
        radius: 24,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Sheen(
                    color: Tokens.accent,
                    radius: 20,
                    child: SizedBox.square(
                      dimension: 40,
                      child: Icon(Icons.add, color: Tokens.bg),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(note, style: _muted),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
