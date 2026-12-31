import 'package:flutter/material.dart';

import '../../logic/format.dart';
import '../../logic/suggestion.dart';
import '../../theme/tokens.dart';

/// "Target 40×10 on every set", with the figure in the theme's colour.
class TargetLine extends StatelessWidget {
  const TargetLine(
    this.target, {
    super.key,
    required this.label,
    required this.bodyweight,
    this.textKey,
  });

  final Key? textKey;

  final Target target;

  /// The word before the figure.
  final String label;
  final bool bodyweight;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: fmtSet(
            SetLog(target.weightKg, target.reps),
            bodyweight: bodyweight,
          ),
          style: TextStyle(fontWeight: FontWeight.w700, color: Tokens.accent),
        ),
        const TextSpan(text: ' on every set'),
      ],
    ),
    key: textKey,
    style: TextStyle(fontSize: 16, color: Tokens.soft),
  );
}

/// One set: its number, what it is, and how that compares with the time before.
class SetRow extends StatelessWidget {
  const SetRow({
    super.key,
    required this.number,
    required this.value,
    required this.valueColor,
    required this.note,
    required this.noteColor,
    this.current = false,
    this.onTap,
  });

  final int number;
  final String value;
  final Color valueColor;
  final String note;
  final Color noteColor;

  /// The row that is picked out from the others.
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: Key('set-$number-row'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: current ? Tokens.control : null,
          borderRadius: BorderRadius.circular(16),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '$number',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: valueColor,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * 0.5,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    key: Key('set-$number-value'),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: valueColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  note,
                  key: Key('set-$number-note'),
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 15, color: noteColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
