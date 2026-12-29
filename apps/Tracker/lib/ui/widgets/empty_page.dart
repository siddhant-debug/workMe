import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// A screen with nothing to show: a drawing, what is missing and a way to add
/// it. It scrolls when it does not fit.
class EmptyPage extends StatelessWidget {
  const EmptyPage({
    super.key,
    required this.top,
    required this.art,
    required this.title,
    required this.text,
    required this.actions,
  });

  final Widget top;
  final Widget art;
  final String title;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: LayoutBuilder(
      builder: (context, page) => ListView(
        padding: EdgeInsets.zero,
        children: [
          // At least the screen's height, so the buttons sit at the bottom.
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: page.maxHeight),
            child: IntrinsicHeight(child: _content()),
          ),
        ],
      ),
    ),
  );

  Widget _content() => Padding(
    // 120 clears the floating tab bar.
    padding: const EdgeInsets.fromLTRB(Tokens.side, 12, Tokens.side, 120),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        top,
        const Spacer(),
        const SizedBox(height: 20),
        ExcludeSemantics(child: art),
        const SizedBox(height: 22),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: Tokens.muted,
          ),
        ),
        const SizedBox(height: 20),
        const Spacer(),
        ...actions,
      ],
    ),
  );
}

/// A dashed outline around [child].
class Dashed extends StatelessWidget {
  const Dashed({
    super.key,
    this.width,
    required this.height,
    required this.radius,
    this.color,
    this.child,
  });

  /// Null is a faded muted.
  final Color? color;

  final double? width;
  final double height;
  final double radius;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashPainter(
      color ?? Tokens.muted.withValues(alpha: 0.5),
      radius,
    ),
    child: SizedBox(width: width, height: height, child: child),
  );
}

/// [path] in dashes.
Path dashes(Path path) {
  final out = Path();
  for (final m in path.computeMetrics()) {
    for (var at = 0.0; at < m.length; at += 14) {
      out.addPath(m.extractPath(at, at + 8), Offset.zero);
    }
  }
  return out;
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color, this.radius);

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    dashes(
      Path()..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          Radius.circular(radius),
        ),
      ),
    ),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color,
  );

  @override
  bool shouldRepaint(_DashPainter old) =>
      old.color != color || old.radius != radius;
}
