import 'package:flutter/material.dart';

import '../../logic/format.dart';
import '../../logic/suggestion.dart';
import '../../theme/tokens.dart';

/// One text per set, so that "25×12" can never break across lines.
class SetTokens extends StatelessWidget {
  const SetTokens(this.sets, {super.key, this.bodyweight = false});

  final List<SetLog> sets;
  final bool bodyweight;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 2,
      children: [
        for (final s in sets)
          Text(
            fmtSet(s, bodyweight: bodyweight),
            softWrap: false,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Tokens.muted,
            ),
          ),
      ],
    );
  }
}
