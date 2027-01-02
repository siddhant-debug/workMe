import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../logic/chart_dates.dart';
import '../../logic/format.dart';
import '../../theme/tokens.dart';

/// One amount per session, oldest first: a line with the amount above a point
/// and its date under it. Points sit by calendar day. Only the labels that fit
/// side by side are written, always the newest. It sits on a hero card.
class VolumeChart extends StatelessWidget {
  const VolumeChart({super.key, required this.points, required this.format});

  final List<(DateTime, double)> points;
  final String Function(double) format;

  /// From the highest point to the lowest.
  static const _plot = 90.0;

  /// From a point to its amount: clear of the largest dot.
  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final first = points.first.$1;
    // In UTC, so that a clock change does not shorten a day.
    final start = DateTime.utc(first.year, first.month, first.day);
    final days = [
      for (final (d, _) in points)
        DateTime.utc(d.year, d.month, d.day).difference(start).inDays,
    ];
    final values = [for (final (_, v) in points) v];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);

    final valueStyle = TextStyle(
      color: Tokens.onHero,
      fontSize: 15,
      fontWeight: FontWeight.w700,
      // Where the line or a dot is behind it, the amount still reads.
      shadows: [
        for (var i = 0; i < 3; i++) Shadow(color: Tokens.hero, blurRadius: 5),
      ],
    );
    final dateStyle = TextStyle(
      color: Tokens.onHero,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    final bold = MediaQuery.boldTextOf(context);
    Size measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style
              .merge(style)
              .merge(
                bold ? const TextStyle(fontWeight: FontWeight.bold) : null,
              ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    String date(int i) =>
        '${points[i].$1.day} ${months[points[i].$1.month - 1]}';

    final valueSizes = [for (final v in values) measure(format(v), valueStyle)];
    final dateSizes = [
      for (var i = 0; i < points.length; i++) measure(date(i), dateStyle),
    ];
    final widest = [
      for (final s in valueSizes) s.width,
      for (final s in dateSizes) s.width,
    ].reduce(math.max);
    final valueHeight = valueSizes.first.height;
    final top = valueHeight + _gap;
    // Room under the lowest point for an amount that moves there.
    final baseline = top + _plot + valueHeight + _gap + 2;
    final height = baseline + 4 + dateSizes.first.height;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // Room for half a label at each end.
        final inset = math.min(widest / 2, width / 3);
        final span = days.last;
        final dayWidth = span == 0 ? 1.0 : (width - 2 * inset) / span;
        final spots = [
          for (var i = 0; i < points.length; i++)
            Offset(
              span == 0 ? width / 2 : inset + days[i] * dayWidth,
              top +
                  _plot *
                      (high == low
                          ? 0.5
                          : 1 - (values[i] - low) / (high - low)),
            ),
        ];
        double left(int i, Size size) => (spots[i].dx - size.width / 2).clamp(
          0.0,
          math.max(0.0, width - size.width),
        );
        // The last session of a day speaks for it.
        final labelled = [
          for (final d in chartDateDays(days, minGap: (widest + 6) / dayWidth))
            days.lastIndexOf(d),
        ];

        // Above its point, unless the line runs through there and not below.
        double amountTop(int i) {
          final x = left(i, valueSizes[i]);
          final size = valueSizes[i];
          final above = spots[i].dy - size.height - _gap;
          final below = spots[i].dy + _gap;
          final crossed =
              _crosses(spots, Offset(x, above) & size) &&
              !_crosses(spots, Offset(x, below) & size);
          return crossed ? below : above;
        }

        return SizedBox(
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _Line(spots, Tokens.heroAccent)),
              ),
              for (final i in labelled) ...[
                Positioned(
                  left: left(i, valueSizes[i]),
                  top: amountTop(i),
                  child: Text(
                    format(values[i]),
                    softWrap: false,
                    style: valueStyle,
                  ),
                ),
                Positioned(
                  left: left(i, dateSizes[i]),
                  top: baseline + 4,
                  child: Text(date(i), softWrap: false, style: dateStyle),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Whether the line through [spots] passes through [box].
bool _crosses(List<Offset> spots, Rect box) {
  // Half the line's width.
  final area = box.inflate(3);
  for (var i = 1; i < spots.length; i++) {
    final a = spots[i - 1];
    final b = spots[i];
    final from = math.max(area.left, a.dx);
    final to = math.min(area.right, b.dx);
    if (from > to) continue;
    double y(double x) => a.dy + (b.dy - a.dy) * (x - a.dx) / (b.dx - a.dx);
    // Two sessions of one day make an upright piece.
    final y1 = a.dx == b.dx ? a.dy : y(from);
    final y2 = a.dx == b.dx ? b.dy : y(to);
    if (math.max(y1, y2) >= area.top && math.min(y1, y2) <= area.bottom) {
      return true;
    }
  }
  return false;
}

class _Line extends CustomPainter {
  const _Line(this.spots, this.color);

  final List<Offset> spots;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Thinner once there are many, so that the line stays readable.
    final many = spots.length > 20;
    final path = Path()..moveTo(spots.first.dx, spots.first.dy);
    for (final s in spots.skip(1)) {
      path.lineTo(s.dx, s.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = many ? 4 : 6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final paint = Paint()..color = color;
    for (final s in spots) {
      canvas.drawCircle(s, many ? 3 : 8, paint);
    }
    // The newest one stands out.
    canvas.drawCircle(spots.last, many ? 6 : 10, paint);
  }

  @override
  bool shouldRepaint(_Line old) =>
      old.spots.toString() != spots.toString() || old.color != color;
}
