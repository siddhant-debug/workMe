import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'sheen.dart';

/// A row of equal-width choices, one of them selected.
class Segments<T> extends StatelessWidget {
  const Segments({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelect,
    this.keyOf,
    this.glossy = false,
  });

  /// The glassy look on each pill.
  final bool glossy;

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
            child: Semantics(
              key: keyOf?.call(v),
              container: true,
              button: true,
              selected: v == selected,
              child: GestureDetector(
                onTap: () => onSelect(v),
                behavior: HitTestBehavior.opaque,
                child: _pill(v),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _pill(T v) {
    final fill = v == selected ? Tokens.selected : Tokens.control;
    final pill = Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: glossy
          ? null
          : BoxDecoration(
              color: fill,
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
    );
    return glossy
        ? Sheen(color: fill, radius: Tokens.pill, child: pill)
        : pill;
  }
}
