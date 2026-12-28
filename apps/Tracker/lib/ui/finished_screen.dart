import 'package:flutter/material.dart';

import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/workout_summary.dart';
import '../theme/tokens.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/primary_button.dart';
import 'widgets/section_head.dart';
import 'widgets/sheet_row.dart';

/// Shown once a workout with sets is finished. Everything is saved by then.
class FinishedScreen extends StatelessWidget {
  const FinishedScreen({
    super.key,
    required this.planName,
    required this.summary,
    this.bodyweight = const {},
  });

  final String planName;
  final WorkoutSummary summary;

  /// Names of the exercises whose weight is on top of the body.
  final Set<String> bodyweight;

  @override
  Widget build(BuildContext context) {
    final toBeat = summary.toBeat.length;
    final beaten = summary.beaten.length;
    final counted = toBeat > 0 && beaten > 0;
    final done = summary.exercisesDone.length;
    final fresh = summary.baselines.length;
    final line = [
      '$done ${done == 1 ? 'exercise' : 'exercises'} finished',
      if (fresh > 0) '$fresh new ${fresh == 1 ? 'baseline' : 'baselines'} set',
    ].join(', ');

    return Scaffold(
      body: PanelPage(
        bottomInset: 40 + MediaQuery.paddingOf(context).bottom,
        top: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              planName,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Display('Workout done', 44),
          ],
        ),
        hero: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (counted) const HeroCaption('Targets beaten', ''),
            _Rise(
              child: Display(
                counted ? '$beaten of $toBeat' : 'Done',
                124,
                color: Tokens.accent,
                textKey: const Key('finished-hero'),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              toBeat > 0 && beaten == 0
                  ? '0 of $toBeat targets beaten. $line.'
                  : '$line.',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Tokens.accent,
              ),
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              'Done',
              () => Navigator.of(context).pop(),
              key: const Key('finished-done'),
            ),
          ],
        ),
        sheet: [
          if (summary.gains.isNotEmpty) ...[
            const SectionHead(
              'What you beat',
              trailing: Text(
                'kg × reps',
                style: TextStyle(fontSize: 14, color: Tokens.muted),
              ),
            ),
            for (final (i, g) in summary.gains.indexed)
              SheetRow(
                g.name,
                '${fmtSet(g.before, bodyweight: bodyweight.contains(g.name))}'
                ' → '
                '${fmtSet(g.after, bodyweight: bodyweight.contains(g.name))}',
                value: g.change,
                first: i == 0,
              ),
            const SizedBox(height: 22),
          ],
          if (summary.baselines.isNotEmpty) ...[
            const SectionHead('New baseline'),
            for (final (i, e) in summary.baselines.indexed)
              SheetRow(
                e.name,
                'Next time there is a target to beat',
                value: fmtSet(
                  bestSet(e.done)!,
                  bodyweight: bodyweight.contains(e.name),
                ),
                first: i == 0,
              ),
          ],
        ],
      ),
    );
  }
}

/// Fades in and rises 12 px, once. Still when the phone asks for no motion.
class _Rise extends StatelessWidget {
  const _Rise({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - v)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
