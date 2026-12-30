import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/muscles.dart';
import '../../theme/tokens.dart';
import 'body_diagram.dart';

const _cardHeight = 480.0;

/// The part of the card's width each column of names takes.
const _columnShare = 0.27;

/// How wide the figure is in its 200 units, hands included.
const _bodyWidth = 146.0;

const _labelStyle = TextStyle(
  fontSize: 13,
  height: 1.25,
  fontWeight: FontWeight.w700,
);

/// Takes figure coordinates to a box of [size]: the whole body, in the middle,
/// between the two columns of names.
({double scale, Offset shift}) _fit(Size size) {
  final scale = math.min(
    size.width * (1 - 2 * _columnShare) / _bodyWidth,
    size.height / 460,
  );
  return (
    scale: scale,
    shift: Offset(size.width / 2, size.height / 2) - Offset(100, 225) * scale,
  );
}

/// Where the middle of a muscle's box misses it, or two lines would cross.
const _moved = <Muscle, Offset>{
  Muscle.bicepsShort: Offset(56, 127),
  Muscle.bicepsLong: Offset(43, 150),
  Muscle.tricepsLateral: Offset(46, 127),
  Muscle.tricepsLong: Offset(55, 144),
  Muscle.quadsOuter: Offset(75, 296),
  Muscle.sideDelt: Offset(45, 96),
  Muscle.traps: Offset(92, 86),
};

/// The muscle a group's line points to on each side of the body.
const _groupPoints = <BodySide, Map<BodyPart, Muscle>>{
  BodySide.front: {
    BodyPart.shoulders: Muscle.frontDelt,
    BodyPart.chest: Muscle.lowerChest,
    BodyPart.arms: Muscle.bicepsShort,
    BodyPart.core: Muscle.abs,
    BodyPart.legs: Muscle.quadsOuter,
  },
  BodySide.back: {
    BodyPart.shoulders: Muscle.rearDelt,
    BodyPart.back: Muscle.lats,
    BodyPart.arms: Muscle.tricepsLong,
    BodyPart.legs: Muscle.hamstringsOuter,
  },
};

/// The point of [m]'s left half that its line starts from, in figure
/// coordinates.
@visibleForTesting
Offset zoomPoint(Muscle m) => _moved[m] ?? leftMuscles[m]!.getBounds().center;

/// Where a point of the figure lands in a map of [size].
@visibleForTesting
Offset figurePoint(Offset point, Size size) {
  final f = _fit(size);
  return point * f.scale + f.shift;
}

typedef _Name = ({
  String key,
  String text,
  Offset point,
  bool chosen,
  VoidCallback onTap,
});

/// The whole body with a line to a name for each muscle of [part], or for each
/// muscle group when [part] is null. Tap a name or the figure to choose.
class MuscleMap extends StatelessWidget {
  const MuscleMap({
    super.key,
    required this.part,
    required this.side,
    required this.selected,
    required this.onSelect,
    required this.onPart,
  });

  final BodyPart? part;
  final BodySide side;
  final Muscle? selected;
  final ValueChanged<Muscle> onSelect;
  final ValueChanged<BodyPart> onPart;

  List<_Name> _names() {
    final part = this.part;
    return [
      if (part == null)
        for (final MapEntry(key: p, value: m) in _groupPoints[side]!.entries)
          (
            key: 'guide-chip-group-${p.name}',
            text: p.label,
            point: zoomPoint(m),
            chosen: false,
            onTap: () => onPart(p),
          )
      else
        for (final m in Muscle.values)
          if (m.part == part && m.side == side)
            (
              key: 'guide-chip-${m.name}',
              text: m.label.replaceFirst(' (', '\n('),
              point: zoomPoint(m),
              chosen: selected == m,
              onTap: () => onSelect(m),
            ),
    ]..sort((a, b) => a.point.dy.compareTo(b.point.dy));
  }

  @override
  Widget build(BuildContext context) {
    final names = _names();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.control,
        borderRadius: BorderRadius.circular(24),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final column = box.maxWidth * _columnShare;
          // Very large text does not fit beside the body, so the names move
          // under it rather than breaking inside a word.
          if (_longestWord(context, names) > column - 12) {
            return _stacked(box.maxWidth, names);
          }
          final size = Size(box.maxWidth, _cardHeight);
          final places = _places(context, names, size, column);
          return SizedBox(
            height: size.height,
            child: Stack(
              children: [
                Positioned.fill(child: _figure(size)),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _LinePainter([
                        for (final (i, n) in names.indexed)
                          (
                            from: figurePoint(
                              places[i].left
                                  ? n.point
                                  : Offset(200 - n.point.dx, n.point.dy),
                              size,
                            ),
                            to: Offset(
                              places[i].left ? column : size.width - column,
                              places[i].centre,
                            ),
                            chosen: n.chosen,
                          ),
                      ]),
                    ),
                  ),
                ),
                for (final (i, n) in names.indexed)
                  Positioned(
                    left: places[i].left ? 0 : null,
                    right: places[i].left ? null : 0,
                    width: column,
                    top: places[i].centre - places[i].height / 2,
                    height: places[i].height,
                    child: _Label(n, alignLeft: places[i].left),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _figure(Size size) => Semantics(
    label: '${part?.label ?? 'All'} muscles, ${side.name} view',
    child: GestureDetector(
      key: const Key('guide-figure'),
      onTapUp: (d) => _tap(d.localPosition, size),
      child: CustomPaint(size: size, painter: _BodyPainter(side, selected)),
    ),
  );

  Widget _stacked(double width, List<_Name> names) => Column(
    children: [
      _figure(Size(width, _cardHeight)),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [for (final n in names) _Label(n)],
        ),
      ),
    ],
  );

  /// Names take turns left and right, each as level with its muscle as the
  /// names above it allow.
  List<({bool left, double centre, double height})> _places(
    BuildContext context,
    List<_Name> names,
    Size size,
    double column,
  ) {
    final places = <({bool left, double centre, double height})>[];
    final bottom = <bool, double>{true: 0, false: 0};
    for (final (i, n) in names.indexed) {
      final left = i.isEven;
      final height = math.max(
        44.0,
        _measure(context, n.text, column - 10).height + 8,
      );
      final centre = math.max(
        figurePoint(n.point, size).dy,
        bottom[left]! + height / 2,
      );
      bottom[left] = centre + height / 2;
      places.add((left: left, centre: centre, height: height));
    }
    return places;
  }

  Size _measure(BuildContext context, String text, double width) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(_labelStyle),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final size = painter.size;
    painter.dispose();
    return size;
  }

  double _longestWord(BuildContext context, List<_Name> names) {
    var longest = 0.0;
    for (final n in names) {
      for (final word in n.text.split(RegExp(r'\s'))) {
        longest = math.max(
          longest,
          _measure(context, word, double.infinity).width,
        );
      }
    }
    return longest;
  }

  void _tap(Offset at, Size size) {
    final f = _fit(size);
    var point = (at - f.shift) / f.scale;
    // The right half mirrors the left one.
    if (point.dx > 100) point = Offset(200 - point.dx, point.dy);
    for (final m in Muscle.values) {
      if (!muscleOnSide(m, side) || !leftMuscles[m]!.contains(point)) continue;
      if (part == null) return onPart(m.part);
      if (m.part == part) return onSelect(m);
    }
  }
}

class _Label extends StatelessWidget {
  const _Label(this.name, {this.alignLeft});

  final _Name name;

  /// Which edge of its column the name sits on; null when not in a column.
  final bool? alignLeft;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: name.chosen,
      child: InkWell(
        key: Key(name.key),
        onTap: name.onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Align(
            alignment: (alignLeft ?? true)
                ? Alignment.centerLeft
                : Alignment.centerRight,
            widthFactor: alignLeft == null ? 1 : null,
            heightFactor: alignLeft == null ? 1 : null,
            child: Text(
              name.text,
              textAlign: (alignLeft ?? true) ? TextAlign.left : TextAlign.right,
              style: _labelStyle.copyWith(
                color: name.chosen ? Tokens.accent : Tokens.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BodyPainter extends CustomPainter {
  _BodyPainter(this.side, this.selected);

  final Palette palette = Tokens.palette;
  final BodySide side;
  final Muscle? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final f = _fit(size);
    canvas
      ..save()
      ..translate(f.shift.dx, f.shift.dy)
      ..scale(f.scale);
    paintBody(canvas, palette: palette, side: side, primary: [?selected]);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      old.palette != palette ||
      old.side != side ||
      old.selected != selected;
}

typedef _Line = ({Offset from, Offset to, bool chosen});

/// A line from each muscle to its name.
class _LinePainter extends CustomPainter {
  _LinePainter(this.lines);

  final Palette palette = Tokens.palette;
  final List<_Line> lines;

  @override
  void paint(Canvas canvas, Size size) {
    for (final l in lines) {
      final color = l.chosen ? palette.accent : palette.muted;
      final elbow = l.to.translate(l.to.dx < size.width / 2 ? 9 : -9, 0);
      canvas.drawPath(
        Path()
          ..moveTo(l.to.dx, l.to.dy)
          ..lineTo(elbow.dx, elbow.dy)
          ..lineTo(l.from.dx, l.from.dy),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = l.chosen ? 2 : 1.2,
      );
      canvas.drawCircle(l.from, 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.palette != palette ||
      old.lines.length != lines.length ||
      !old.lines.indexed.every((e) => lines[e.$1] == e.$2);
}
