import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// A row of equal-width choices, one of them selected.
class Segments<T> extends StatelessWidget {
  const Segments({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelect,
    this.keyOf,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;
  final Key Function(T)? keyOf;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, v) in values.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              key: keyOf?.call(v),
              onTap: () => onSelect(v),
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: v == selected ? Tokens.text : Tokens.control,
                  borderRadius: BorderRadius.circular(Tokens.pill),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label(v),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: v == selected ? Tokens.bg : Tokens.muted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
