import 'package:flutter/material.dart';

import '../../data/exercise_catalogue.dart';
import '../../theme/tokens.dart';

/// All / Push / Pull / Legs buttons with equal widths and gaps.
class DayFilters extends StatelessWidget {
  const DayFilters({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  /// Null is "All".
  final ExerciseCategory? selected;
  final ValueChanged<ExerciseCategory?> onSelect;

  @override
  Widget build(BuildContext context) {
    final pills = [
      _Pill('All', selected == null, () => onSelect(null)),
      for (final c in ExerciseCategory.values)
        _Pill(
          '${c.name[0].toUpperCase()}${c.name.substring(1)}',
          selected == c,
          () => onSelect(c),
        ),
    ];
    return Row(
      children: [
        for (final (i, pill) in pills.indexed) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: pill),
        ],
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.on, this.onTap);

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? Tokens.green.withValues(alpha: 0.22) : Tokens.glassFill,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: on ? Tokens.green : Tokens.glassBorder),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: on ? Tokens.green : Tokens.soft,
            ),
          ),
        ),
      ),
    );
  }
}
