import 'package:flutter/material.dart';

import '../../data/muscles.dart';
import '../../theme/tokens.dart';

/// Front and back view of a body. [primary] muscles are filled with the
/// theme's accent, [secondary] ones with its helping colour and an accent
/// outline, and the rest stay dim. It is an illustration drawn in code, not a
/// photograph. Give it a height; it fills the height it gets.
class BodyDiagram extends StatelessWidget {
  const BodyDiagram({
    super.key,
    this.primary = const [],
    this.secondary = const [],
  });

  final List<Muscle> primary;
  final List<Muscle> secondary;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.control,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
        child: Row(
          children: [
            for (final side in BodySide.values)
              Expanded(
                child: Column(
                  children: [
                    Text(
                      side == BodySide.front ? 'Front view' : 'Back view',
                      style: TextStyle(
                        color: Tokens.muted,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: _w / _h,
                        child: CustomPaint(
                          key: Key('body-${side.name}'),
                          painter: _BodyPainter(
                            side: side,
                            primary: primary,
                            secondary: secondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const _w = 200.0;
const _h = 450.0;

/// Reads "M x y L x y Q cx cy x y Z" into a Path.
Path _path(String d) {
  final t = d.trim().split(RegExp(r'\s+'));
  final p = Path();
  var i = 0;
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    switch (t[i++]) {
      case 'M':
        p.moveTo(n(), n());
      case 'L':
        p.lineTo(n(), n());
      case 'Q':
        final cx = n(), cy = n();
        p.quadraticBezierTo(cx, cy, n(), n());
      case 'Z':
        p.close();
    }
  }
  return p;
}

Path _mirrored(Path left) {
  final m = Matrix4.identity()
    ..translateByDouble(_w, 0, 0, 1)
    ..scaleByDouble(-1, 1, 1, 1);
  return Path()
    ..addPath(left, Offset.zero)
    ..addPath(left.transform(m.storage), Offset.zero);
}

/// Muscle shapes, the left half of the body. The right half is mirrored.
const _left = <Muscle, String>{
  Muscle.upperChest: 'M 99 77 Q 82 72 68 79 Q 67 88 69 95 Q 84 89 99 95 Z',
  Muscle.lowerChest: 'M 99 98 Q 84 92 70 98 Q 67 113 80 119 Q 93 122 99 113 Z',
  Muscle.frontDelt:
      'M 65 75 Q 54 77 51 91 Q 52 104 59 112 Q 68 101 67 89 Q 68 80 65 75 Z',
  Muscle.sideDelt:
      'M 61 74 Q 43 76 41 96 Q 41 108 46 115 Q 51 104 49 93 Q 51 79 61 74 Z',
  Muscle.rearDelt:
      'M 62 77 Q 45 77 42 96 Q 42 107 47 113 Q 57 105 66 93 Q 70 83 62 77 Z',
  Muscle.bicepsLong:
      'M 47 117 Q 38 134 40 156 Q 43 164 49 161 Q 46 138 50 115 Z',
  Muscle.bicepsShort:
      'M 53 114 Q 64 128 61 146 Q 57 159 51 160 Q 48 138 53 114 Z',
  Muscle.brachialis:
      'M 39 154 Q 37 162 39 170 Q 44 171 48 167 Q 42 163 39 154 Z',
  Muscle.forearms:
      'M 38 171 Q 28 188 29 212 L 30 228 L 37 229 Q 39 212 47 198 '
      'Q 54 186 53 169 Q 46 177 38 171 Z',
  Muscle.tricepsLong:
      'M 57 112 Q 66 126 61 146 Q 56 160 49 160 Q 49 142 56 114 Z',
  Muscle.tricepsLateral:
      'M 50 115 Q 40 124 40 141 Q 41 151 46 149 Q 54 134 55 114 Z',
  Muscle.tricepsMedial:
      'M 40 154 Q 39 165 44 170 Q 50 168 52 162 Q 47 160 46 152 Z',
  Muscle.traps:
      'M 100 50 Q 93 54 92 62 Q 81 72 66 76 Q 80 81 86 91 Q 95 108 100 134 Z',
  Muscle.lats:
      'M 68 106 Q 78 119 96 126 L 97 142 Q 91 156 87 176 Q 80 170 77 152 '
      'Q 68 128 68 106 Z',
  Muscle.midBack:
      'M 71 92 Q 78 82 84 92 Q 91 104 96 122 Q 84 119 74 112 Q 69 103 71 92 Z',
  Muscle.lowerBack: 'M 99 142 Q 91 160 88 180 Q 87 196 92 205 L 99 211 Z',
  Muscle.abs:
      'M 99 123 L 90 125 Q 88 132 89 138 Q 94 140 99 138 Z '
      'M 99 141 Q 94 142 89 141 Q 88 149 89 156 Q 94 158 99 156 Z '
      'M 99 159 Q 94 160 89 159 Q 88 168 90 175 Q 94 177 99 175 Z '
      'M 99 178 Q 94 179 90 178 Q 89 196 96 214 L 99 216 Z',
  Muscle.obliques:
      'M 76 133 Q 83 138 86 146 Q 85 170 87 196 Q 89 208 93 218 '
      'Q 83 213 79 203 Q 83 186 80 168 Q 76 150 76 133 Z',
  Muscle.quadsCentre:
      'M 84 232 Q 74 262 79 294 Q 81 310 84 319 Q 90 306 91 284 '
      'Q 93 256 87 233 Z',
  Muscle.quadsOuter:
      'M 73 232 Q 65 258 70 296 Q 72 314 79 325 Q 82 306 77 284 '
      'Q 74 256 82 231 Z',
  Muscle.quadsInner:
      'M 93 286 Q 98 298 96 313 Q 94 330 87 328 Q 83 320 87 308 '
      'Q 92 298 93 286 Z',
  Muscle.adductors:
      'M 99 229 Q 92 230 89 233 Q 95 254 94 280 Q 99 270 99 250 Z',
  Muscle.glutes: 'M 99 213 Q 87 205 77 215 Q 68 230 72 243 Q 85 256 99 244 Z',
  Muscle.hamstringsOuter:
      'M 72 250 Q 66 278 72 307 Q 75 321 79 329 Q 84 302 85 282 '
      'Q 86 265 84 254 Z',
  Muscle.hamstringsInner:
      'M 88 255 Q 85 282 87 308 Q 88 320 90 329 Q 95 308 97 286 '
      'Q 100 262 98 250 Z',
  Muscle.calves:
      'M 81 340 Q 68 352 71 372 Q 74 387 82 391 Q 84 365 81 340 Z '
      'M 84 343 Q 83 368 86 393 Q 94 384 95 367 Q 96 351 84 343 Z',
};

const _arm =
    'M 66 72 Q 42 74 39 96 Q 38 106 41 116 Q 35 134 37 160 Q 36 166 34 174 '
    'Q 25 188 26 212 L 27 232 Q 22 240 24 252 Q 27 262 34 258 '
    'Q 40 256 40 246 Q 44 244 42 236 L 40 230 Q 42 212 51 198 '
    'Q 58 184 56 166 Q 62 152 63 138 Q 67 124 66 112';

const _body =
    'M 90 40 L 90 60 Q 82 68 66 72 Q 60 90 66 112 Q 69 128 73 146 '
    'Q 79 170 78 188 Q 76 204 72 218 Q 64 244 67 276 Q 69 306 76 328 '
    'Q 77 338 73 348 Q 66 362 71 384 Q 76 398 80 420 Q 78 430 70 440 '
    'Q 74 446 92 443 Q 93 432 90 420 Q 92 396 96 380 Q 99 358 93 342 '
    'Q 90 334 93 322 Q 99 300 100 270 L 100 232';

/// Detail nobody can tap: it only makes the figure read as a body.
const _frontDetail = [
  'M 91 55 Q 82 66 68 72 Q 82 74 92 71 Z',
  'M 92 46 Q 93 60 99 72 Q 97 58 95 46 Z',
  'M 71 122 L 82 130 Q 76 131 73 129 Z',
  'M 73 133 L 80 141 Q 76 141 74 139 Z',
  'M 82 334 Q 78 341 83 346 Q 90 341 88 334 Q 85 331 82 334 Z',
  'M 78 352 Q 71 372 81 408 L 83 408 Q 82 378 82 352 Z',
  'M 89 352 Q 96 366 90 388 Q 86 370 89 352 Z',
];
const _backDetail = [
  'M 77 172 Q 84 182 85 200 Q 80 206 76 207 Q 82 190 77 172 Z',
  'M 82 394 Q 84 408 83 424 L 87 424 Q 87 408 86 396 Z',
];

/// The left half of each muscle.
final Map<Muscle, Path> leftMuscles = {
  for (final e in _left.entries) e.key: _path(e.value),
};

/// Both halves of each muscle.
final Map<Muscle, Path> muscleShapes = {
  for (final e in leftMuscles.entries) e.key: _mirrored(e.value),
};

/// Whether [m] is drawn on [side]. The forearms show on both.
bool muscleOnSide(Muscle m, BodySide side) =>
    m.side == side || m == Muscle.forearms;

Path _details(List<String> all) =>
    _mirrored(all.fold(Path(), (p, d) => p..addPath(_path(d), Offset.zero)));

// The outlines are left open down the middle, so no line splits the body;
// their fills are closed along it.
final Path _armLine = _mirrored(_path(_arm));
final Path _armFill = _mirrored(_path('$_arm Z'));
final Path _bodyLine = _mirrored(_path(_body));
final Path _bodyFill = _mirrored(_path('$_body L 100 40 Z'));
final Path _frontDetails = _details(_frontDetail);
final Path _backDetails = _details(_backDetail);

/// A shine over [color], lit from the top left of [bounds].
Paint _gloss(Color color, Rect bounds) => Paint()
  ..shader = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color.lerp(color, const Color(0xFFFFFFFF), 0.28)!,
      color,
      Color.lerp(color, const Color(0xFF000000), 0.24)!,
    ],
    stops: const [0, 0.5, 1],
  ).createShader(bounds);

/// Draws one side of the body in a 200 by 450 space, in [palette]'s colours.
/// [zoom] is how far the canvas is scaled past the whole figure, so that the
/// lines do not grow with it.
void paintBody(
  Canvas canvas, {
  required Palette palette,
  required BodySide side,
  List<Muscle> primary = const [],
  List<Muscle> secondary = const [],
  double zoom = 1,
}) {
  final thin = 1 / zoom;
  final skin = Paint()..color = palette.bg;
  final line = Paint()
    ..color = palette.muted.withValues(alpha: 0.7)
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = 1.3 * thin;
  for (final (fill, edge) in [(_bodyFill, _bodyLine), (_armFill, _armLine)]) {
    canvas.drawPath(fill, skin);
    canvas.drawPath(edge, line);
  }
  final head = Rect.fromCenter(
    center: const Offset(100, 29),
    width: 28,
    height: 36,
  );
  canvas.drawOval(head, skin);
  canvas.drawOval(head, line);
  canvas.drawPath(
    side == BodySide.front ? _frontDetails : _backDetails,
    Paint()..color = palette.line.withValues(alpha: 0.6),
  );

  for (final m in Muscle.values) {
    if (!muscleOnSide(m, side)) continue;
    final shape = muscleShapes[m]!;
    final main = primary.contains(m);
    final helping = !main && secondary.contains(m);
    if (main) {
      // The glow that lifts a main muscle off the body.
      canvas.drawPath(
        shape,
        Paint()
          ..color = palette.accent.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
    canvas.drawPath(
      shape,
      _gloss(
        main
            ? palette.accent
            : helping
            ? Tokens.helping
            : palette.line,
        leftMuscles[m]!.getBounds(),
      ),
    );
    canvas.drawPath(
      shape,
      Paint()
        ..color = main || helping
            ? palette.accent
            : palette.muted.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        // The outline is what tells a helping muscle from an unused one.
        ..strokeWidth = (helping ? 2.2 : 0.7) * thin,
    );
  }
}

class _BodyPainter extends CustomPainter {
  _BodyPainter({
    required this.side,
    required this.primary,
    required this.secondary,
  });

  /// The theme it was made in: another one needs painting again.
  final Palette palette = Tokens.palette;

  final BodySide side;
  final List<Muscle> primary;
  final List<Muscle> secondary;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _w, size.height / _h);
    paintBody(
      canvas,
      palette: palette,
      side: side,
      primary: primary,
      secondary: secondary,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      old.palette != palette ||
      old.side != side ||
      old.primary != primary ||
      old.secondary != secondary;
}
