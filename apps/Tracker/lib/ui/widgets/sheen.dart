import 'package:flutter/material.dart';

import 'glass.dart';

/// The glassy look of a coloured box: its own colour, lighter at the top and
/// darker at the bottom, with a thin light line along the top edge. Nothing is
/// blurred or see-through.
class Sheen extends StatelessWidget {
  const Sheen({
    super.key,
    required this.color,
    required this.radius,
    required this.child,
  });

  final Color color;
  final double radius;
  final Widget child;

  /// How much white at the top, black at the bottom and how bright the line.
  static (double, double, double) _strength(Color color) {
    final light = color.computeLuminance();
    // A very light colour washes out, and a near-black one turns grey.
    if (light > 0.75) return (0.07, 0.04, 0.45);
    if (light > 0.4) return (0.15, 0.04, 0.45);
    if (light < 0.05) return (0.03, 0.10, 0.17);
    return (0.07, 0.08, 0.28);
  }

  /// The fill. [color] stays on it, so it still says what the box's colour is.
  static BoxDecoration decoration(Color color, double radius) {
    final (top, bottom, _) = _strength(color);
    return BoxDecoration(
      color: color,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(color, Colors.white, top)!,
          color,
          Color.lerp(color, Colors.black, bottom)!,
        ],
      ),
      borderRadius: BorderRadius.circular(radius),
    );
  }

  /// The line along the top, painted over the box.
  static CustomPainter edge(Color color, double radius) => GlassEdge(
    color: Colors.white,
    top: _strength(color).$3,
    rest: 0,
    radius: radius,
  );

  /// The same look as the background of a button. It hides the button's own
  /// pressed highlight, so it changes its colour itself while pressed.
  static ButtonStyle onButton(ButtonStyle style, Color color, double radius) =>
      style.copyWith(
        backgroundBuilder: (_, states, child) => Sheen(
          color: states.contains(WidgetState.pressed) ? _pressed(color) : color,
          radius: radius,
          child: child!,
        ),
      );

  /// A light box goes darker, a near-black one lighter.
  static Color _pressed(Color color) => color.computeLuminance() < 0.05
      ? Color.lerp(color, Colors.white, 0.14)!
      : Color.lerp(color, Colors.black, 0.16)!;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: edge(color, radius),
      child: DecoratedBox(decoration: decoration(color, radius), child: child),
    );
  }
}
