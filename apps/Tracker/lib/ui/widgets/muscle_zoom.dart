import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/muscles.dart';
import '../../theme/tokens.dart';
import 'body_diagram.dart';

/// The piece of the 200 by 450 figure shown for each body part.
const _regions = <BodyPart, Rect>{
  BodyPart.chest: Rect.fromLTRB(44, 52, 103, 152),
  BodyPart.shoulders: Rect.fromLTRB(32, 48, 103, 150),
  BodyPart.arms: Rect.fromLTRB(22, 68, 90, 238),
  BodyPart.back: Rect.fromLTRB(46, 44, 103, 218),
  BodyPart.core: Rect.fromLTRB(56, 110, 103, 226),
  BodyPart.legs: Rect.fromLTRB(56, 204, 103, 404),
};

/// The part of the card the figure takes; the labels take the rest.
const _figureShare = 0.52;
const _cardHeight = 430.0;
const _labelStyle = TextStyle(
  fontSize: 15,
  height: 1.25,
  fontWeight: FontWeight.w700,
);

/// Takes figure coordinates to a box of [size] showing [part].
({double scale, Offset shift}) _fit(BodyPart part, Size size) {
  final r = _regions[part]!;
  final scale = math.min(size.width / r.width, size.height / r.height);
  return (
    scale: scale,
    shift: Offset(size.width / 2, size.height / 2) - r.center * scale,
  );
}

/// Where the middles of two muscles are so level that their lines would cross,
/// a point higher or lower in the muscle is used instead.
const _moved = <Muscle, Offset>{
  Muscle.bicepsShort: Offset(56, 127),
  Muscle.bicepsLong: Offset(43, 150),
  Muscle.tricepsLateral: Offset(46, 127),
  Muscle.tricepsLong: Offset(55, 144),
  Muscle.quadsOuter: Offset(75, 296),
  // Their shapes miss the middle of their box.
  Muscle.sideDelt: Offset(45, 96),
  Muscle.traps: Offset(92, 86),
};

/// The point of [m]'s left half that its line starts from, in figure
/// coordinates.
@visibleForTesting
Offset zoomPoint(Muscle m) => _moved[m] ?? leftMuscles[m]!.getBounds().center;

/// Where [m] sits in a figure box of [size] showing [part].
@visibleForTesting
Offset zoomAnchor(BodyPart part, BodySide side, Muscle m, Size size) {
  final f = _fit(part, size);
  return zoomPoint(m) * f.scale + f.shift;
}

/// The muscles of [part] seen from [side], top to bottom.
List<Muscle> _shown(BodyPart part, BodySide side) => [
  for (final m in Muscle.values)
    if (m.part == part && m.side == side) m,
]..sort((a, b) => zoomPoint(a).dy.compareTo(zoomPoint(b).dy));

/// One body part, enlarged, with a line to a name for each of its muscles.
/// Tap a name or a muscle to choose it.
class MuscleZoom extends StatelessWidget {
  const MuscleZoom({
    super.key,
    required this.part,
    required this.side,
    required this.selected,
    required this.onSelect,
  });

  final BodyPart part;
  final BodySide side;
  final Muscle? selected;
  final ValueChanged<Muscle> onSelect;

  @override
  Widget build(BuildContext context) {
    final muscles = _shown(part, side);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.control,
        borderRadius: BorderRadius.circular(24),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final figureWidth = box.maxWidth * _figureShare;
          // The names are measured, so large text makes the card taller
          // instead of running one name into the next.
          final row = math.max(
            60.0,
            _tallest(context, muscles, box.maxWidth - figureWidth - 28) + 16,
          );
          final height = math.max(_cardHeight, muscles.length * row);
          final figure = Size(figureWidth, height);
          final step = height / muscles.length;
          return SizedBox(
            height: height,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  width: figure.width,
                  height: figure.height,
                  child: Semantics(
                    label: '${part.label} muscles, ${side.name} view',
                    child: GestureDetector(
                      key: const Key('guide-figure'),
                      onTapUp: (d) => _tap(d.localPosition, figure, muscles),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: CustomPaint(
                          painter: _ZoomPainter(part, side, selected),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _LinePainter(
                        anchors: [
                          for (final m in muscles)
                            zoomAnchor(part, side, m, figure),
                        ],
                        chosen: selected == null
                            ? -1
                            : muscles.indexOf(selected!),
                        labelLeft: figure.width,
                      ),
                    ),
                  ),
                ),
                for (final (i, m) in muscles.indexed)
                  Positioned(
                    left: figure.width + 4,
                    right: 8,
                    top: i * step,
                    height: step,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _Label(
                        muscle: m,
                        selected: selected == m,
                        onTap: () => onSelect(m),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The height of the tallest of the names when [width] wide.
  double _tallest(BuildContext context, List<Muscle> muscles, double width) {
    final style = DefaultTextStyle.of(context).style.merge(_labelStyle);
    var tallest = 0.0;
    for (final m in muscles) {
      final text = TextPainter(
        text: TextSpan(text: m.label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: width);
      tallest = math.max(tallest, text.height + 8);
      text.dispose();
    }
    return tallest;
  }

  void _tap(Offset at, Size size, List<Muscle> muscles) {
    final f = _fit(part, size);
    final point = (at - f.shift) / f.scale;
    for (final m in muscles) {
      if (muscleShapes[m]!.contains(point)) return onSelect(m);
    }
  }
}

class _Label extends StatelessWidget {
  const _Label({
    required this.muscle,
    required this.selected,
    required this.onTap,
  });

  final Muscle muscle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: Key('guide-chip-${muscle.name}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          // Only as tall as its words, so the rows stay apart.
          child: Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: Text(
              muscle.label,
              style: _labelStyle.copyWith(
                color: selected ? Tokens.accent : Tokens.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoomPainter extends CustomPainter {
  _ZoomPainter(this.part, this.side, this.selected);

  final Palette palette = Tokens.palette;
  final BodyPart part;
  final BodySide side;
  final Muscle? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final f = _fit(part, size);
    canvas
      ..save()
      ..translate(f.shift.dx, f.shift.dy)
      ..scale(f.scale)
      // Only this half: the names need the room the other one would take.
      ..clipRect(const Rect.fromLTRB(0, 0, 101, 450));
    paintBody(
      canvas,
      palette: palette,
      side: side,
      primary: [?selected],
      // Past twice the size, lines stay as thick as they were.
      zoom: math.max(1, f.scale / 1.6),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ZoomPainter old) =>
      old.palette != palette ||
      old.part != part ||
      old.side != side ||
      old.selected != selected;
}

/// A line from each muscle to its name. The names are spread evenly down the
/// card, in the order of the muscles.
class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.anchors,
    required this.chosen,
    required this.labelLeft,
  });

  final Palette palette = Tokens.palette;
  final List<Offset> anchors;
  final int chosen;
  final double labelLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.height / anchors.length;
    for (final (i, from) in anchors.indexed) {
      final y = (i + 0.5) * step;
      final color = i == chosen ? palette.accent : palette.muted;
      final line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = i == chosen ? 2 : 1.2;
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..lineTo(labelLeft - 6, y)
          ..lineTo(labelLeft + 8, y),
        line,
      );
      canvas.drawCircle(from, 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.palette != palette ||
      old.chosen != chosen ||
      old.labelLeft != labelLeft ||
      old.anchors.length != anchors.length ||
      !old.anchors.indexed.every((e) => anchors[e.$1] == e.$2);
}
