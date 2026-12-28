import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'display.dart';
import 'round_back_button.dart';

/// The top panel of a pushed screen: back button, title, optional caption.
class PushedTop extends StatelessWidget {
  const PushedTop(this.title, {super.key, this.caption});

  final String title;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const RoundBackButton(),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Display(title, 34),
              if (caption != null)
                Text(
                  caption!,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Tokens.muted,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
