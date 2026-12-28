import 'package:flutter/material.dart';

/// Hero text: one line that shrinks to fit, never wraps and never clips.
class Display extends StatelessWidget {
  const Display(
    this.text,
    this.size, {
    super.key,
    this.color,
    this.textKey,
  });

  final String text;
  final double size;

  /// Null takes the colour of the text around it.
  final Color? color;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        key: textKey,
        maxLines: 1,
        softWrap: false,
        // It is already large, so it grows less than the rest.
        textScaler: MediaQuery.textScalerOf(
          context,
        ).clamp(maxScaleFactor: 1.3),
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.035 * size,
          height: 1.05,
          color: color,
        ),
      ),
    );
  }
}
