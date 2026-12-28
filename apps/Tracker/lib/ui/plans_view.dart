import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/muscles.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'muscle_views.dart';
import 'plan_builder_screen.dart';
import 'split_builder_screen.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/section_head.dart';
import 'widgets/split_line.dart';
import 'workout_screen.dart';

const _shownExercises = 2;

TextStyle get _muted => TextStyle(
  fontSize: 14,
  fontWeight: FontWeight.w500,
  color: Tokens.muted,
);

BorderSide get _divider => BorderSide(color: Tokens.line, width: 1.5);

/// "Trained 3 days ago", from calendar days, not hours.
String _trainedText(DateTime? last, DateTime now) {
  if (last == null) return 'Never trained';
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(last.year, last.month, last.day)).inDays;
  if (days <= 0) return 'Trained today';
  if (days == 1) return 'Trained yesterday';
  return 'Trained $days days ago';
}

/// One weekly split: the hero when Today follows it, a row of the sheet when
/// not. With no split it is the hero that asks to pick one.
class _SplitSection extends ConsumerWidget {
  const _SplitSection({super.key, required this.split, required this.onOpen});

  final SplitSummary? split;

  /// Opens the builder, for a new split when the argument is null.
  final void Function(SplitSummary?) onOpen;

  void _changed(WidgetRef ref) => ref
    ..invalidate(splitsProvider)
    ..invalidate(todayStatsProvider);

  Future<void> _follow(WidgetRef ref, SplitSummary s) async {
    final db = await ref.read(databaseProvider.future);
    await db.setActiveSplit(s.split.id);
    _changed(ref);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    SplitSummary s,
  ) async {
    final ok = await showDialog<bool>(
      // Outside the hero card, whose colours a dialog must not take.
      context: Navigator.of(context).context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete ${s.split.name}?'),
        content: const Text('Your plans and sessions are kept.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Delete split'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final db = await ref.read(databaseProvider.future);
    await db.deleteSplit(s.split.id);
    _changed(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = split;
    if (s == null) return _pick();
    final names = s.names.map((n) => n ?? 'Rest');
    if (s.split.isActive) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: HeroCaption('Following', '')),
              _menu(context, ref, s, Tokens.heroAccent),
            ],
          ),
          Display(s.split.name, 60, color: Tokens.heroAccent),
          const SizedBox(height: 8),
          // No day is marked as today on this tab.
          SplitLine(s.names, -1),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.split.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(names.join(' → '), style: _muted),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: () => _follow(ref, s),
            style: FilledButton.styleFrom(
              backgroundColor: Tokens.control,
              foregroundColor: Tokens.text,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text('Follow'),
          ),
          _menu(context, ref, s, Tokens.text),
        ],
      ),
    );
  }

  Widget _pick() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Display('Pick a split', 60, color: Tokens.heroAccent),
        const SizedBox(height: 8),
        Text(
          'Follow one, or make a new split with the plus button.',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Tokens.heroAccent,
          ),
        ),
      ],
    );
  }

  Widget _menu(
    BuildContext context,
    WidgetRef ref,
    SplitSummary s,
    Color color,
  ) {
    return PopupMenuButton<String>(
      tooltip: 'Options for ${s.split.name}',
      icon: Icon(Icons.more_horiz, color: color),
      onSelected: (v) =>
          v == 'edit' ? onOpen(s) : _delete(context, ref, s),
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'edit', child: Text('Edit')),
        PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
  }
}

class PlansView extends ConsumerWidget {
  const PlansView({super.key});

  Future<void> _push(BuildContext context, WidgetRef ref, Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    // Sessions and plans may have changed.
    ref
      ..invalidate(plansProvider)
      ..invalidate(splitsProvider)
      ..invalidate(todayStatsProvider);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    PlanSummary s,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete ${s.plan.name}?'),
        content: const Text('Sessions you already logged are kept.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Delete plan'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final db = await ref.read(databaseProvider.future);
    await db.deletePlan(s.plan.id);
    ref
      ..invalidate(plansProvider)
      ..invalidate(splitsProvider)
      ..invalidate(todayStatsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(plansProvider);
    final now = ref.watch(clockProvider)();
    return plans.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load plans: $e')),
      data: (list) => _page(context, ref, list, now),
    );
  }

  Widget _page(
    BuildContext context,
    WidgetRef ref,
    List<PlanSummary> list,
    DateTime now,
  ) {
    // Splits are made of plans, so without a plan there is nothing to show.
    final splits = list.isEmpty
        ? const <SplitSummary>[]
        : ref.watch(splitsProvider).value ?? const [];
    final followed = splits.where((s) => s.split.isActive).firstOrNull;
    void openSplit(SplitSummary? editing) => _push(
      context,
      ref,
      SplitBuilderScreen(
        plans: [for (final s in list) s.plan],
        editing: editing,
      ),
    );

    return PanelPage(
      top: Row(
        children: [
          const Expanded(child: Display('Workout', 44)),
          const SizedBox(width: 12),
          PopupMenuButton<String>(
            tooltip: 'Add',
            icon: const Icon(Icons.add),
            style: IconButton.styleFrom(
              backgroundColor: Tokens.control,
              foregroundColor: Tokens.text,
              minimumSize: const Size(44, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onSelected: (v) => v == 'plan'
                ? _push(context, ref, const PlanBuilderScreen())
                : openSplit(null),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'plan', child: Text('New plan')),
              if (list.isNotEmpty)
                const PopupMenuItem(value: 'split', child: Text('New split')),
            ],
          ),
        ],
      ),
      hero: list.isEmpty
          ? null
          : _SplitSection(
              key: ValueKey(followed?.split.id),
              split: followed,
              onOpen: openSplit,
            ),
      sheet: [
        for (final s in splits)
          if (!s.split.isActive)
            _SplitSection(
              key: ValueKey(s.split.id),
              split: s,
              onOpen: openSplit,
            ),
        if (list.isEmpty) ...[
          const SectionHead('No plans yet'),
          Text('Build one from the exercise catalogue.', style: _muted),
          const SizedBox(height: 16),
        ] else ...[
          const SectionHead('Plans'),
          for (final s in list)
            _PlanRow(
              key: ValueKey(s.plan.id),
              summary: s,
              trained: _trainedText(s.lastTrained, now),
              onStart: () =>
                  _push(context, ref, WorkoutScreen(planId: s.plan.id)),
              onMenu: (v) {
                if (v == 'edit') {
                  _push(context, ref, PlanBuilderScreen(editing: s.plan));
                } else {
                  _delete(context, ref, s);
                }
              },
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _push(context, ref, const MuscleGuideScreen()),
            icon: const Icon(Icons.accessibility_new),
            label: const Text('Muscle guide'),
          ),
        ),
      ],
    );
  }
}

/// One plan. Tapping it or its play button starts it.
class _PlanRow extends StatefulWidget {
  const _PlanRow({
    super.key,
    required this.summary,
    required this.trained,
    required this.onStart,
    required this.onMenu,
  });

  final PlanSummary summary;
  final String trained;
  final VoidCallback onStart;
  final void Function(String) onMenu;

  @override
  State<_PlanRow> createState() => _PlanRowState();
}

class _PlanRowState extends State<_PlanRow> with AutomaticKeepAliveClientMixin {
  bool _open = false;

  /// An open list stays open when it is scrolled out of sight.
  @override
  bool get wantKeepAlive => _open;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = widget.summary;
    const count = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onStart,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(border: Border(top: _divider)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.plan.name,
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.05,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.count == 1 ? '1 exercise' : '${s.count} exercises',
                        style: count,
                      ),
                      Text(widget.trained, style: count),
                      if (!_open && s.names.isNotEmpty)
                        Text(
                          s.names.take(_shownExercises).join(', '),
                          style: _muted,
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Options for ${s.plan.name}',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: widget.onMenu,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
                IconButton(
                  tooltip: 'Start ${s.plan.name}',
                  onPressed: widget.onStart,
                  style: IconButton.styleFrom(
                    backgroundColor: Tokens.accent,
                    foregroundColor: Tokens.bg,
                    fixedSize: const Size(56, 56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow),
                ),
              ],
            ),
            if (_open)
              for (final n in s.names) _ExerciseRow(n),
            if (s.names.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () {
                    setState(() => _open = !_open);
                    updateKeepAlive();
                  },
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                  ),
                  child: Text(_open ? 'Hide exercises' : 'Show exercises'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One exercise of an open plan, with its muscles.
class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final muscles = muscleInfo(name).summary;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (muscles.isNotEmpty) Text(muscles, style: _muted),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Muscles for $name',
            onPressed: () => showMuscleSheet(context, name),
            icon: Icon(
              Icons.accessibility_new,
              size: 20,
              color: Tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}
