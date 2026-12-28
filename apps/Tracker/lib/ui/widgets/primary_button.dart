import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'press_shrink.dart';

/// The one lime button of a screen.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.label, this.onPressed, {super.key, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return PressShrink(
      builder: (states) => FilledButton(
        onPressed: onPressed,
        statesController: states,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(58),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          textStyle: const TextStyle(
            fontFamily: Tokens.font,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon), const SizedBox(width: 8)],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    );
  }
}
