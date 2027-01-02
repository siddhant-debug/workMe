import 'package:flutter/material.dart';

import '../../logic/format.dart';
import '../../logic/suggestion.dart';
import '../../theme/tokens.dart';

/// One chip per set, so that "25×12" can never break across lines.
class SetTokens extends StatelessWidget {
  const SetTokens(this.sets, {super.key, this.bodyweight = false});

  final List<SetLog> sets;
  final bool bodyweight;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final s in sets)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: Tokens.control,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              fmtSet(s, bodyweight: bodyweight),
              softWrap: false,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Tokens.text,
              ),
            ),
          ),
      ],
    );
  }
}
