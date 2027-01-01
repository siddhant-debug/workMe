import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/file_tools.dart';
import '../db/database.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'save_failed.dart';
import 'widgets/primary_button.dart';
import 'widgets/pushed_top.dart';
import 'widgets/square_button.dart';

/// Builds a split: plans and rest days in the order they repeat.
class SplitBuilderScreen extends ConsumerStatefulWidget {
  const SplitBuilderScreen({super.key, required this.plans, this.editing});

  final List<DayPlan> plans;
  final SplitSummary? editing;

  @override
  ConsumerState<SplitBuilderScreen> createState() => _SplitBuilderState();
}

class _SplitBuilderState extends ConsumerState<SplitBuilderScreen> {
  late final _name = TextEditingController(text: widget.editing?.split.name);

  /// A plan id, or null for rest. The first of each pair only keeps the rows
  /// apart while they are dragged.
  late final List<(int, int?)> _days = [
    for (final d in widget.editing?.days ?? const <int?>[]) (_next++, d),
  ];
  int _next = 0;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _dayName(int? planId) => planId == null
      ? 'Rest'
      : widget.plans.firstWhere((p) => p.id == planId).name;

  void _add(int? planId) => setState(() {
    _days.add((_next++, planId));
    _error = null;
  });

  Future<void> _save() async {
    if (_busy) return;
    _busy = true;
    final messenger = ScaffoldMessenger.of(context);
    final tools = ref.read(fileToolsProvider);
    try {
      final name = _name.text.trim();
      final db = await ref.read(databaseProvider.future);
      final taken = (await db.allSplits()).any(
        (s) => s.name == name && s.id != widget.editing?.split.id,
      );
      final error = name.isEmpty
          ? 'Give the split a name.'
          : taken
          ? 'A split with that name already exists.'
          : _days.every((d) => d.$2 == null)
          ? 'Add at least one plan day.'
          : null;
      if (error != null) {
        _busy = false;
        setState(() => _error = error);
        return;
      }
      await db.saveSplit(
        id: widget.editing?.split.id,
        name: name,
        days: [for (final d in _days) d.$2],
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e, stack) {
      _busy = false;
      await saveFailed(messenger, tools, e, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    const side = EdgeInsets.symmetric(horizontal: Tokens.side);
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A reorderable list cannot be a PanelPage, so the top stays put.
          ColoredBox(
            color: Tokens.top,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    Tokens.side,
                    MediaQuery.paddingOf(context).top + 12,
                    Tokens.side,
                    18,
                  ),
                  child: PushedTop(
                    widget.editing == null ? 'New split' : 'Edit split',
                  ),
                ),
                SizedBox(
                  height: Tokens.panelRadius,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Tokens.bg,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(Tokens.panelRadius),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: 20),
              buildDefaultDragHandles: false,
              // Flat while it is dragged, with no shadow.
              proxyDecorator: (child, _, _) =>
                  Material(color: Tokens.control, child: child),
              header: Padding(
                padding: side,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'The days repeat in this order. A missed day waits for you.',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('splitName'),
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        hintText: 'Name, for example Upper Lower',
                        hintMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in widget.plans)
                          _DayButton(
                            key: Key('add-day-${p.id}'),
                            icon: Icons.add,
                            label: p.name,
                            onPressed: () => _add(p.id),
                          ),
                        _DayButton(
                          key: const Key('add-rest'),
                          icon: Icons.bedtime_outlined,
                          label: 'Rest day',
                          onPressed: () => _add(null),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
              itemCount: _days.length,
              onReorderItem: (from, to) => setState(() {
                _days.insert(to, _days.removeAt(from));
              }),
              itemBuilder: (context, i) {
                final (key, planId) = _days[i];
                return Padding(
                  key: ValueKey(key),
                  padding: side,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 62),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        top: i == 0
                            ? BorderSide.none
                            : BorderSide(color: Tokens.line, width: 1.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        if (planId == null)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Icon(
                              Icons.bedtime_outlined,
                              size: 18,
                              color: Tokens.muted,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            'Day ${i + 1} · ${_dayName(planId)}',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: planId == null
                                  ? Tokens.muted
                                  : Tokens.text,
                            ),
                          ),
                        ),
                        SquareButton(
                          key: Key('remove-day-$i'),
                          Icons.close,
                          'Remove day ${i + 1}',
                          () => setState(() => _days.removeAt(i)),
                        ),
                        ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Icon(Icons.drag_handle, color: Tokens.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Tokens.side,
                8,
                Tokens.side,
                12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error!,
                        style: TextStyle(color: Tokens.coral),
                      ),
                    ),
                  PrimaryButton('Save split', _save),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Adds one day to the end of the split.
class _DayButton extends StatelessWidget {
  const _DayButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}
