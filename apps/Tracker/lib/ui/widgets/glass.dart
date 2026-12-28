import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'panel_page.dart';

/// The frosted glass of the floating bar. It fades with [shown].
///
/// The blur sits outside the fade, because a blur inside a fading layer has
/// nothing behind it to blur. Its strength follows the fade instead.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.shown = true,
    this.fadeKey,
  });

  final Widget child;
  final bool shown;

  /// The key of the [AnimatedOpacity] inside.
  final Key? fadeKey;

  /// How much of the bar's own colour lies over what is behind it. Lower is
  /// more see-through, but then the labels cannot be read on every theme.
  static const tint = 0.66;
  static const _blur = 22.0;
  static const _colour = 1.7;
  static const radius = 33.0;
  static const _fade = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    final solid = MediaQuery.highContrastOf(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _fade;
    final face = AnimatedOpacity(
      key: fadeKey,
      opacity: shown ? 1 : 0,
      duration: duration,
      child: CustomPaint(
        foregroundPainter: GlassEdge(
          color: Tokens.text,
          top: 0.35,
          rest: 0.17,
          radius: radius,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Tokens.control.withValues(alpha: solid ? 1 : tint),
            borderRadius: BorderRadius.circular(radius),
            // Only around the glass: under it, it would make it murky.
            boxShadow: const [
              BoxShadow(
                color: Color(0x77000000),
                blurRadius: 30,
                offset: Offset(0, 12),
                blurStyle: BlurStyle.outer,
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: shown ? 1 : 0),
              duration: duration,
              builder: (_, v, _) => BackdropFilter(
                enabled: v > 0 && !solid,
                filter: ImageFilter.compose(
                  outer: _saturate(1 + (_colour - 1) * v),
                  inner: ImageFilter.blur(sigmaX: _blur * v, sigmaY: _blur * v),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        face,
      ],
    );
  }

  static ColorFilter _saturate(double s) {
    final r = 0.2126 * (1 - s);
    final g = 0.7152 * (1 - s);
    final b = 0.0722 * (1 - s);
    return ColorFilter.matrix([
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0, //
      r, g, b + s, 0, 0, //
      0, 0, 0, 1, 0, //
    ]);
  }
}

/// A thin light line around glass, brightest at the top.
class GlassEdge extends CustomPainter {
  const GlassEdge({
    required this.color,
    required this.top,
    required this.rest,
    required this.radius,
  });

  final Color color;
  final double top;
  final double rest;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: top),
            color.withValues(alpha: rest),
          ],
          stops: const [0, 0.5],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(GlassEdge old) =>
      old.color != color ||
      old.top != top ||
      old.rest != rest ||
      old.radius != radius;
}

/// The look of a small round button: a see-through circle, 44 × 44, with a
/// light edge. It has no blur, which cannot be seen on a plain colour and is
/// slow in a long list. [builder] gets the button's style.
class GlassCircle extends StatelessWidget {
  const GlassCircle({super.key, required this.builder});

  final Widget Function(ButtonStyle style) builder;

  @override
  Widget build(BuildContext context) {
    final onHero = context.findAncestorWidgetOfExactType<OnHero>() != null;
    final color = onHero ? Tokens.onHero : Tokens.text;
    return CustomPaint(
      foregroundPainter: GlassEdge(
        color: color,
        top: 0.2,
        rest: 0.14,
        radius: 22,
      ),
      child: builder(
        IconButton.styleFrom(
          backgroundColor: color.withValues(alpha: 0.09),
          foregroundColor: color,
          fixedSize: const Size(44, 44),
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: const CircleBorder(),
        ),
      ),
    );
  }
}
