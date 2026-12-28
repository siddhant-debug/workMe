import 'package:flutter/material.dart';

import 'glass.dart';
import 'press_shrink.dart';

/// A small round icon button, 44 × 44.
class SquareButton extends StatelessWidget {
  const SquareButton(this.icon, this.tooltip, this.onPressed, {super.key});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return PressShrink(
      builder: (states) => GlassCircle(
        builder: (style) => IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          statesController: states,
          style: style,
          icon: Icon(icon),
        ),
      ),
    );
  }
}
