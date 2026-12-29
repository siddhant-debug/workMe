import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import 'setup_screen.dart';
import 'widgets/primary_button.dart';
import 'workout_screen.dart';

/// The button of History and Progress before the first workout: starts the
/// plan Today would, or offers a ready one when there is none.
class FirstWorkoutButton extends ConsumerWidget {
  const FirstWorkoutButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(todayStatsProvider).value;
    if (stats == null) return const SizedBox.shrink();
    final plan = stats.next?.plan;
    if (plan == null) {
      return PrimaryButton(
        'Pick a ready plan',
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const SetupScreen(startAtPlan: true),
          ),
        ),
        key: const Key('empty-ready'),
      );
    }
    return PrimaryButton('Start ${plan.name}', () async {
      final container = ProviderScope.containerOf(context);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => WorkoutScreen(planId: plan.id)),
      );
      container
        ..invalidate(todayStatsProvider)
        ..invalidate(historyProvider)
        ..invalidate(progressOverviewProvider)
        ..invalidate(exerciseSessionsProvider);
    }, key: const Key('empty-start'));
  }
}
