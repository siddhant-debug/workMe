import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'press_shrink.dart';
import 'sheen.dart';

/// The one lime button of a screen.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(
    this.label,
    this.onPressed, {
    super.key,
    this.icon,
    this.background,
    this.foreground,
    this.height = 58,
    this.glossy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Null uses the theme's colours.
  final Color? background;
  final Color? foreground;
  final double height;

  /// The glassy look of [Sheen].
  final bool glossy;

  @override
  Widget build(BuildContext context) {
    var style = FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      minimumSize: Size.fromHeight(height),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      textStyle: const TextStyle(
        fontFamily: Tokens.font,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    );
    if (glossy) {
      style = Sheen.onButton(style, background ?? Tokens.accent, Tokens.pill);
    }
    return PressShrink(
      builder: (states) => FilledButton(
        onPressed: onPressed,
        statesController: states,
        style: style,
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
