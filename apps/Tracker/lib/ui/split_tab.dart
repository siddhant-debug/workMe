import 'package:flutter/material.dart';

import '../logic/format.dart';
import '../logic/week_plan.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/primary_button.dart';
import 'widgets/sheen.dart';

const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// "5 workouts, 2 rest days".
String _counts(List<int?> days) {
  final rest = days.where((d) => d == null).length;
  final work = days.length - rest;
  return [
    '$work ${work == 1 ? 'workout' : 'workouts'}',
    if (rest > 0) '$rest rest ${rest == 1 ? 'day' : 'days'}',
  ].join(', ');
}

/// One split: a glassy card when it is followed, a plain box when not.
class SplitCard extends StatelessWidget {
  const SplitCard({
    super.key,
    required this.split,
    required this.onFollow,
    required this.onEdit,
    required this.onDelete,
  });

  final SplitSummary split;
  final VoidCallback onFollow;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  Widget _menu(Color color) => PopupMenuButton<String>(
    tooltip: 'Options for ${split.split.name}',
    icon: Icon(Icons.more_horiz, color: color),
    onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'edit', child: Text('Edit')),
      PopupMenuItem(value: 'delete', child: Text('Delete')),
    ],
  );

  @override
  Widget build(BuildContext context) =>
      split.split.isActive ? _followed() : _other();

  Widget _followed() {
    return Sheen(
      key: const Key('followed-split'),
      color: Tokens.hero,
      radius: Tokens.panelRadius,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: OnHero(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: HeroCaption('Following', _counts(split.days)),
                  ),
                  _menu(Tokens.heroAccent),
                ],
              ),
              Display(split.split.name, 36, color: Tokens.onHero),
              const SizedBox(height: 14),
              _DayBoxes(split, color: Tokens.onHero),
              const SizedBox(height: 16),
              PrimaryButton(
                'Edit split',
                onEdit,
                key: const Key('edit-split'),
                glossy: true,
                height: 52,
                background: Tokens.heroAccent,
                foreground: Tokens.hero,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _other() {
    return Sheen(
      color: Tokens.control,
      radius: 24,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // Follow drops under the name when both do not fit.
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            split.split.name,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _counts(split.days),
                            style: TextStyle(
                              fontSize: 14,
                              color: Tokens.muted,
                            ),
                          ),
                        ],
                      ),
                      FilledButton(
                        onPressed: onFollow,
                        style: FilledButton.styleFrom(
                          backgroundColor: Tokens.selected,
                          foregroundColor: Tokens.bg,
                          minimumSize: const Size(44, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                        ),
                        child: const Text('Follow'),
                      ),
                    ],
                  ),
                ),
                _menu(Tokens.text),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _DayBoxes(split, color: Tokens.text),
            ),
          ],
        ),
      ),
    );
  }
}

/// The days of a split, a box each. A week fills the line under its letters;
/// any other length is numbered and scrolls sideways.
class _DayBoxes extends StatelessWidget {
  const _DayBoxes(this.split, {required this.color});

  final SplitSummary split;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final labels = dayLabels(split.names);
    final week = labels.length == 7;
    Widget box(int i) {
      final label = labels[i];
      final head = week ? _letters[i] : '${i + 1}';
      final date = DateTime(2024, 1, 1 + i); // 1 Jan 2024 was a Monday.
      return Semantics(
        key: Key('split-day-$i'),
        container: true,
        label:
            '${week ? weekdayName(date) : 'Day ${i + 1}'}, '
            '${split.names[i] ?? 'Rest'}',
        excludeSemantics: true,
        child: Column(
          children: [
            Text(
              head,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              constraints: const BoxConstraints(minHeight: 36),
              width: double.infinity,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: label == null ? 0.06 : 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: label == null
                  ? Icon(Icons.bedtime_outlined, size: 16, color: color)
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      );
    }

    if (week) {
      return Row(
        children: [
          for (var i = 0; i < 7; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(child: box(i)),
          ],
        ],
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            SizedBox(width: 52, child: box(i)),
          ],
        ],
      ),
    );
  }
}
