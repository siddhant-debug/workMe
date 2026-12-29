import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// The bold line above a hero number. Both sides may wrap.
class HeroCaption extends StatelessWidget {
  const HeroCaption(this.left, this.right, {super.key});

  final String left;
  final String right;

  static TextStyle get _style => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: Tokens.heroAccent,
  );

  @override
  Widget build(BuildContext context) {
    if (right.isEmpty) return Text(left, style: _style);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(left, style: _style)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(right, textAlign: TextAlign.end, style: _style),
        ),
      ],
    );
  }
}
