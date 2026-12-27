import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'widgets/glass_card.dart';
import 'widgets/round_back_button.dart';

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
      setState(() => _error = error);
      return;
    }
    await db.saveSplit(
      id: widget.editing?.split.id,
      name: name,
      days: [for (final d in _days) d.$2],
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                buildDefaultDragHandles: false,
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const RoundBackButton(),
                    const SizedBox(height: 4),
                    Text(
                      widget.editing == null ? 'New split' : 'Edit split',
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Text(
                      'The days repeat in this order. A missed day waits for you.',
                      style: TextStyle(color: Tokens.muted),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('splitName'),
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: 'Name, for example Upper Lower',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in widget.plans)
                          ActionChip(
                            key: Key('add-day-${p.id}'),
                            avatar: const Icon(Icons.add, size: 18),
                            label: Text(p.name),
                            onPressed: () => _add(p.id),
                          ),
                        ActionChip(
                          key: const Key('add-rest'),
                          avatar: const Icon(Icons.bedtime_outlined, size: 18),
                          label: const Text('Rest day'),
                          onPressed: () => _add(null),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
                itemCount: _days.length,
                onReorderItem: (from, to) => setState(() {
                  _days.insert(to, _days.removeAt(from));
                }),
                itemBuilder: (context, i) {
                  final (key, planId) = _days[i];
                  return Padding(
                    key: ValueKey(key),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      radius: 16,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          if (planId == null)
                            const Padding(
                              padding: EdgeInsets.only(right: 8),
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
                                fontSize: 16,
                                color: planId == null
                                    ? Tokens.muted
                                    : Tokens.text,
                              ),
                            ),
                          ),
                          IconButton(
                            key: Key('remove-day-$i'),
                            tooltip: 'Remove day ${i + 1}',
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: () => setState(() => _days.removeAt(i)),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: const Padding(
                              padding: EdgeInsets.all(10),
                              child: Icon(
                                Icons.drag_handle,
                                color: Tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Tokens.coral),
                      ),
                    ),
                  FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('Save split'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
