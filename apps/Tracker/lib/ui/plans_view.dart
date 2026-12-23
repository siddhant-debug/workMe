import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/muscles.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'muscle_views.dart';
import 'plan_builder_screen.dart';
import 'widgets/glass_card.dart';
import 'workout_screen.dart';

const _shownExercises = 4;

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

class PlansView extends ConsumerWidget {
  const PlansView({super.key});

  Future<void> _push(BuildContext context, WidgetRef ref, Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    // Sessions and plans may have changed.
    ref.invalidate(plansProvider);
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
    ref.invalidate(plansProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(plansProvider);
    final now = ref.watch(clockProvider)();
    return plans.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load plans: $e')),
      data: (list) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
        children: [
          FilledButton.icon(
            onPressed: () => _push(context, ref, const PlanBuilderScreen()),
            icon: const Icon(Icons.add),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: Tokens.glassFill,
              foregroundColor: Tokens.text,
              side: const BorderSide(color: Tokens.glassBorder),
            ),
            label: const Text(
              'New plan',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Column(
                children: [
                  Text(
                    'No plans yet',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Build one from the exercise catalogue.',
                    style: TextStyle(color: Tokens.muted),
                  ),
                ],
              ),
            ),
          for (final s in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GestureDetector(
                onTap: () =>
                    _push(context, ref, WorkoutScreen(planId: s.plan.id)),
                child: GlassCard(
                  radius: 22,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.plan.name,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Options for ${s.plan.name}',
                            icon: const Icon(Icons.more_horiz),
                            onSelected: (v) {
                              if (v == 'edit') {
                                _push(
                                  context,
                                  ref,
                                  PlanBuilderScreen(editing: s.plan),
                                );
                              } else {
                                _delete(context, ref, s);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'edit', child: Text('Edit')),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Text(
                        s.count == 1 ? '1 exercise' : '${s.count} exercises',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Tokens.muted,
                        ),
                      ),
                      Text(
                        _trainedText(s.lastTrained, now),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Tokens.muted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final n in s.names.take(_shownExercises))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      n,
                                      style: const TextStyle(fontSize: 15),
                                    ),
                                    if (muscleInfo(n).summary.isNotEmpty)
                                      Text(
                                        muscleInfo(n).summary,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Tokens.muted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Muscles for $n',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => showMuscleSheet(context, n),
                                icon: const Icon(
                                  Icons.accessibility_new,
                                  size: 20,
                                  color: Tokens.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (s.names.length > _shownExercises)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(
                            '+${s.names.length - _shownExercises} more',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Tokens.muted,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Tooltip(
                        message: 'Start ${s.plan.name}',
                        child: FilledButton.icon(
                          onPressed: () => _push(
                            context,
                            ref,
                            WorkoutScreen(planId: s.plan.id),
                          ),
                          icon: const Icon(Icons.play_arrow, size: 20),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            backgroundColor: Tokens.red,
                            foregroundColor: Colors.white,
                          ),
                          label: const Text(
                            'Start',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          TextButton.icon(
            onPressed: () => _push(context, ref, const MuscleGuideScreen()),
            icon: const Icon(Icons.accessibility_new),
            label: const Text('Muscle guide'),
          ),
        ],
      ),
    );
  }
}
