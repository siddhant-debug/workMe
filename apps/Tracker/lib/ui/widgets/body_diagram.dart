import 'package:flutter/material.dart';

import '../../data/muscles.dart';

/// Front and back view of a body in the style of an anatomy chart: every
/// muscle group has its own colour. When [primary] or [secondary] is given,
/// those muscles stay bright (main ones strongest) and the rest fade, so the
/// worked muscles stand out. It is an illustration drawn in code, not a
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
        color: const Color(0xFFF3F5F4),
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
                      side == BodySide.front ? 'FRONT VIEW' : 'BACK VIEW',
                      style: const TextStyle(
                        color: Color(0xFF5A6660),
                        fontSize: 11,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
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

const _cap =
    'M 64 74 Q 52 74 47 88 Q 46 102 56 104 Q 66 96 67 82 Z';

/// Muscle shapes. Most are drawn for the left half and mirrored.
final Map<Muscle, Path> _shapes = {
  // Front
  Muscle.upperChest: _mirrored(
    _path('M 98 80 Q 82 76 67 84 Q 64 97 74 100 Q 90 98 98 96 Z'),
  ),
  Muscle.lowerChest: _mirrored(
    _path('M 98 99 Q 85 101 72 102 Q 71 117 83 121 Q 95 121 98 113 Z'),
  ),
  Muscle.frontDelt: _mirrored(_path(_cap)),
  Muscle.sideDelt: _mirrored(
    _path('M 49 79 Q 38 83 38 99 Q 42 110 51 104 Q 51 91 49 79 Z'),
  ),
  Muscle.rearDelt: _mirrored(_path(_cap)),
  Muscle.bicepsShort: _mirrored(
    _path('M 51 107 Q 46 127 48 146 Q 55 146 56 130 Q 57 115 55 107 Z'),
  ),
  Muscle.bicepsLong: _mirrored(
    _path('M 44 105 Q 38 125 40 143 Q 46 146 48 143 Q 46 125 50 107 Z'),
  ),
  Muscle.brachialis: _mirrored(
    _path('M 40 143 Q 42 152 49 152 Q 52 147 48 143 Z'),
  ),
  Muscle.forearms: _mirrored(
    _path('M 40 154 Q 30 178 28 210 Q 34 214 38 210 Q 47 182 52 154 Z'),
  ),
  Muscle.abs: _mirrored(
    _path('M 99 126 L 92 127 Q 91 140 93 142 L 99 143 Z '
        'M 99 146 L 92 146 Q 91 158 93 161 L 99 162 Z '
        'M 99 165 L 93 165 Q 92 178 94 182 L 99 183 Z '
        'M 99 186 L 94 186 Q 94 198 97 204 L 99 205 Z'),
  ),
  Muscle.obliques: _mirrored(
    _path('M 90 128 Q 78 150 79 200 Q 87 198 90 192 Z'),
  ),
  Muscle.quadsOuter: _mirrored(
    _path('M 66 258 Q 59 300 66 334 Q 72 333 75 324 Q 72 292 76 258 Z'),
  ),
  Muscle.quadsCentre: _mirrored(
    _path('M 77 256 Q 73 294 77 332 Q 85 334 89 324 Q 89 290 87 256 Z'),
  ),
  Muscle.quadsInner: _mirrored(
    _path('M 89 302 Q 91 324 86 336 Q 94 336 97 326 Q 99 308 93 297 Z'),
  ),
  Muscle.adductors: _mirrored(
    _path('M 88 252 Q 95 268 96 294 Q 100 280 99 252 Z'),
  ),
  // Back
  Muscle.traps: _path(
    'M 100 58 Q 84 64 69 77 Q 84 92 100 120 Q 116 92 131 77 Q 116 64 100 58 Z',
  ),
  Muscle.lats: _mirrored(
    _path('M 72 98 Q 66 132 78 170 Q 90 166 98 154 L 98 128 Q 84 126 72 98 Z'),
  ),
  Muscle.midBack: _mirrored(
    _path('M 84 98 Q 92 102 98 100 L 98 126 Q 90 126 84 118 Z'),
  ),
  Muscle.lowerBack: _mirrored(
    _path('M 92 162 Q 98 166 98 208 Q 90 206 88 198 Q 88 178 92 162 Z'),
  ),
  Muscle.tricepsLateral: _mirrored(
    _path('M 42 101 Q 36 124 40 141 Q 46 143 49 139 Q 46 121 49 103 Z'),
  ),
  Muscle.tricepsLong: _mirrored(
    _path('M 50 103 Q 48 123 50 139 Q 57 141 58 127 Q 59 113 56 103 Z'),
  ),
  Muscle.tricepsMedial: _mirrored(
    _path('M 41 141 Q 45 153 53 151 Q 55 145 49 141 Z'),
  ),
  Muscle.glutes: _mirrored(
    _path('M 99 209 Q 71 207 66 229 Q 72 249 99 245 Z'),
  ),
  Muscle.hamstringsOuter: _mirrored(
    _path('M 66 254 Q 59 298 67 332 Q 74 332 76 324 Q 76 292 78 256 Z'),
  ),
  Muscle.hamstringsInner: _mirrored(
    _path('M 80 256 Q 78 294 81 330 Q 91 330 97 322 Q 99 292 97 256 Z'),
  ),
  Muscle.calves: _mirrored(
    _path('M 66 348 Q 59 374 70 404 Q 78 398 80 386 Q 80 362 76 348 Z '
        'M 81 348 Q 82 372 85 400 Q 93 396 93 382 Q 95 364 89 348 Z'),
  ),
};

/// Anatomy-chart colours, one family per body part.
Color _colour(Muscle m) => switch (m) {
  Muscle.traps => const Color(0xFFD7302B),
  Muscle.upperChest ||
  Muscle.lowerChest ||
  Muscle.lats ||
  Muscle.midBack => const Color(0xFFF28C28),
  Muscle.frontDelt ||
  Muscle.sideDelt ||
  Muscle.rearDelt => const Color(0xFFEE6A22),
  Muscle.bicepsLong ||
  Muscle.bicepsShort ||
  Muscle.brachialis => const Color(0xFFF2C418),
  Muscle.tricepsLong ||
  Muscle.tricepsLateral ||
  Muscle.tricepsMedial => const Color(0xFFE5B813),
  Muscle.forearms => const Color(0xFF6DBE45),
  Muscle.abs || Muscle.obliques => const Color(0xFF1FA39A),
  Muscle.lowerBack => const Color(0xFF168B9C),
  Muscle.glutes => const Color(0xFF2E6FD8),
  Muscle.quadsCentre ||
  Muscle.quadsOuter ||
  Muscle.quadsInner => const Color(0xFF5B4BC9),
  Muscle.adductors => const Color(0xFF7A5BD0),
  Muscle.hamstringsOuter || Muscle.hamstringsInner => const Color(0xFF8E3FB5),
  Muscle.calves => const Color(0xFFC2358F),
};

class _BodyPainter extends CustomPainter {
  _BodyPainter({
    required this.side,
    required this.primary,
    required this.secondary,
  });

  final BodySide side;
  final List<Muscle> primary;
  final List<Muscle> secondary;

  static const _ink = Color(0xFF2A2F2D);

  void _limb(Canvas c, Offset a, Offset b, double w) {
    final ink = Paint()
      ..color = _ink
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w + 2.4;
    final white = Paint()
      ..color = Colors.white
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w;
    for (final mirror in [false, true]) {
      final p = mirror ? Offset(_w - a.dx, a.dy) : a;
      final q = mirror ? Offset(_w - b.dx, b.dy) : b;
      c.drawLine(p, q, ink);
    }
    for (final mirror in [false, true]) {
      final p = mirror ? Offset(_w - a.dx, a.dy) : a;
      final q = mirror ? Offset(_w - b.dx, b.dy) : b;
      c.drawLine(p, q, white);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _w, size.height / _h);

    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final white = Paint()..color = Colors.white;

    // Limbs first, so the torso overlaps their tops.
    _limb(canvas, const Offset(50, 86), const Offset(38, 150), 24);
    _limb(canvas, const Offset(38, 150), const Offset(30, 212), 17);
    _limb(canvas, const Offset(80, 254), const Offset(78, 336), 36);
    _limb(canvas, const Offset(78, 336), const Offset(77, 420), 25);
    for (final x in [24.0, _w - 24.0]) {
      final hand = Rect.fromCenter(center: Offset(x, 224), width: 13, height: 20);
      canvas.drawOval(hand, white);
      canvas.drawOval(hand, line);
    }
    for (final x in [74.0, _w - 74.0]) {
      final foot = Rect.fromCenter(center: Offset(x, 434), width: 26, height: 14);
      canvas.drawOval(foot, white);
      canvas.drawOval(foot, line);
    }
    // Head, neck, torso.
    final head = Rect.fromCenter(
      center: const Offset(100, 27),
      width: 30,
      height: 40,
    );
    canvas.drawOval(head, white);
    canvas.drawOval(head, line);
    final neck = Rect.fromLTWH(91, 44, 18, 20);
    canvas.drawRect(neck, white);
    canvas.drawRect(neck, line);
    final torso = _path(
      'M 62 74 Q 100 60 138 74 L 134 150 L 128 206 L 134 244 '
      'Q 100 256 66 244 L 72 206 L 66 150 Z',
    );
    canvas.drawPath(torso, white);
    canvas.drawPath(torso, line);

    final marked = {...primary, ...secondary};
    final onlySome = marked.isNotEmpty;
    for (final m in Muscle.values) {
      final onThisSide =
          m.side == side || (m == Muscle.forearms) || (m == Muscle.rearDelt && side == BodySide.back);
      if (!onThisSide) continue;
      final shape = _shapes[m]!;
      final double alpha;
      if (!onlySome) {
        alpha = 1;
      } else if (primary.contains(m)) {
        alpha = 1;
      } else if (secondary.contains(m)) {
        alpha = 0.6;
      } else {
        alpha = 0.14;
      }
      canvas.drawPath(shape, Paint()..color = _colour(m).withValues(alpha: alpha));
      final strong = onlySome && primary.contains(m);
      canvas.drawPath(
        shape,
        Paint()
          ..color = _ink.withValues(alpha: onlySome && alpha < 0.5 ? 0.25 : 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strong ? 1.6 : 0.8,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      old.side != side || old.primary != primary || old.secondary != secondary;
}
