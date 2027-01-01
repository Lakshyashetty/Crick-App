import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Our own little drawings for the start of a match and the ways out. They are
/// made of limbs on a 100 by 100 field, so they stay sharp at every size.
enum CricketArt {
  bat,
  bowl,
  striker,
  nonStriker,
  bowler,
  bowled,
  caught,
  caughtBehind,
  caughtBowled,
  runOut,
  lbw,
  stumped,
  retiredHurt,
  mankaded,
  hitWicket,
  absent,
  retiredOut,
  hitTwice,
  obstructing,
  timedOut,
  retired,
}

class CricketPicture extends StatelessWidget {
  const CricketPicture(
    this.art, {
    super.key,
    this.size = 64,
    required this.ink,
    required this.accent,
  });

  final CricketArt art;
  final double size;

  /// The people.
  final Color ink;

  /// Bat, pads and everything else that should catch the eye.
  final Color accent;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _ArtPainter(art, ink, accent),
    ),
  );
}

/// A picture in a round field, as the ways out show it.
class CricketMedallion extends StatelessWidget {
  const CricketMedallion(this.art, {super.key, this.size = 64});

  final CricketArt art;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    clipBehavior: Clip.antiAlias,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF17493B), Color(0xFF1F6B4E), Color(0xFF3B9A57)],
        stops: [0, 0.62, 0.62],
      ),
    ),
    // A little smaller than the field, so that nothing is cut off at the edge.
    child: Transform.scale(
      scale: 0.88,
      child: CricketPicture(
        art,
        size: size,
        ink: const Color(0xFFF7FAF8),
        accent: const Color(0xFFFFD34D),
      ),
    ),
  );
}

/// The joints of one person.
class _Man {
  const _Man({
    required this.head,
    required this.neck,
    required this.hip,
    required this.armA,
    required this.armB,
    required this.legA,
    required this.legB,
    this.facing = 1,
  });

  final Offset head;
  final Offset neck;
  final Offset hip;

  /// Elbow and hand.
  final (Offset, Offset) armA;
  final (Offset, Offset) armB;

  /// Knee and foot.
  final (Offset, Offset) legA;
  final (Offset, Offset) legB;

  /// 1 looks to the right, -1 to the left.
  final double facing;
}

class _ArtPainter extends CustomPainter {
  const _ArtPainter(this.art, this.ink, this.accent);

  final CricketArt art;
  final Color ink;
  final Color accent;

  static const _ballRed = Color(0xFFE5383B);

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.art != art || old.ink != ink || old.accent != accent;

  Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _path(Canvas canvas, List<Offset> points, double width, [Color? color]) =>
      canvas.drawPath(
        Path()..addPolygon(points, false),
        _line(color ?? ink, width),
      );

  void _man(Canvas canvas, _Man m, {bool pads = false, Color? color}) {
    final c = color ?? ink;
    for (final (knee, foot) in [m.legB, m.legA]) {
      _path(canvas, [m.hip, knee, foot], 7, c);
      _path(canvas, [foot, foot + Offset(4.5 * m.facing, 0.4)], 5, c);
      if (pads) {
        final up = Offset.lerp(knee, foot, -0.12)!;
        final low = Offset.lerp(knee, foot, 0.86)!;
        _path(canvas, [up, low], 9.4, c);
        // Straps, so that pads are seen as pads.
        final across = (low - up) / (low - up).distance;
        final side = Offset(-across.dy, across.dx) * 4.2;
        for (final at in const [0.3, 0.62]) {
          final mid = Offset.lerp(up, low, at)!;
          canvas.drawLine(mid - side, mid + side, _line(_shade(c), 1.3));
        }
      }
    }
    // Shoulders are wider than the hips.
    final down = (m.hip - m.neck) / (m.hip - m.neck).distance;
    final side = Offset(-down.dy, down.dx);
    canvas.drawPath(
      Path()..addPolygon([
        m.neck + side * 5.4,
        m.hip + side * 3.6,
        m.hip - side * 3.6,
        m.neck - side * 5.4,
      ], true),
      Paint()..color = c,
    );
    canvas.drawPath(
      Path()..addPolygon([
        m.neck + side * 5.4,
        m.hip + side * 3.6,
        m.hip - side * 3.6,
        m.neck - side * 5.4,
      ], true),
      _line(c, 4),
    );
    for (final (elbow, hand) in [m.armB, m.armA]) {
      _path(canvas, [m.neck + const Offset(0, 1), elbow, hand], 5.4, c);
    }
    canvas.drawCircle(m.head, 6.4, Paint()..color = c);
    // The peak of the cap.
    canvas.drawLine(
      m.head + Offset(2.0 * m.facing, -2.4),
      m.head + Offset(9.4 * m.facing, -1.6),
      _line(c, 2.6),
    );
  }

  Color _shade(Color c) => ThemeData.estimateBrightnessForColor(c) ==
          Brightness.light
      ? const Color(0x55102018)
      : const Color(0x66FFFFFF);

  /// The handle starts at [grip]; the blade ends at [toe].
  void _bat(Canvas canvas, Offset grip, Offset toe, [Color? color]) {
    final whole = toe - grip;
    final along = whole / whole.distance;
    final neck = grip + whole * 0.30;
    canvas.drawLine(grip, neck, _line(color ?? accent, 3));
    canvas.drawLine(
      neck + along * 3,
      toe - along * 3,
      _line(color ?? accent, 7.4)..strokeCap = StrokeCap.round,
    );
  }

  void _ball(Canvas canvas, Offset at, [double r = 4.2]) {
    canvas.drawCircle(at, r, Paint()..color = _ballRed);
    canvas.drawArc(
      Rect.fromCircle(center: at, radius: r * 0.5),
      -0.9,
      2.6,
      false,
      _line(Colors.white, r * 0.24),
    );
  }

  void _speed(Canvas canvas, Offset from, Offset to, {int lines = 3}) {
    final along = (to - from) / (to - from).distance;
    final side = Offset(-along.dy, along.dx) * 3.4;
    for (var i = 0; i < lines; i++) {
      final off = side * (i - (lines - 1) / 2);
      final cut = i.isOdd ? 0.0 : 0.25;
      canvas.drawLine(
        Offset.lerp(from, to, cut)! + off,
        to + off,
        _line(ink.withValues(alpha: 0.75), 1.5),
      );
    }
  }

  /// Three stumps with their feet at [x], [ground]; [lean] in degrees for each.
  void _stumps(
    Canvas canvas,
    double x,
    double ground, {
    double height = 30,
    double gap = 5.4,
    double width = 3,
    List<double> lean = const [0, 0, 0],
    bool bails = true,
    Color? color,
  }) {
    for (var i = 0; i < 3; i++) {
      final foot = Offset(x + gap * (i - 1), ground);
      final angle = lean[i] * math.pi / 180;
      canvas.drawLine(
        foot,
        foot + Offset(math.sin(angle), -math.cos(angle)) * height,
        _line(color ?? accent, width),
      );
    }
    if (bails) {
      canvas.drawLine(
        Offset(x - gap, ground - height - 2),
        Offset(x + gap, ground - height - 2),
        _line(color ?? accent, 2),
      );
    }
  }

  void _flyingBails(Canvas canvas, Offset a, Offset b) {
    canvas.drawLine(a, a + const Offset(5, -4), _line(accent, 2.2));
    canvas.drawLine(b, b + const Offset(6, 2), _line(accent, 2.2));
  }

  void _gloves(Canvas canvas, Offset at, {double size = 1}) {
    for (final side in const [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(at.dx + side * 4.6 * size, at.dy);
      canvas.rotate(side * 0.35);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: 7.6 * size,
            height: 10.5 * size,
          ),
          Radius.circular(3.4 * size),
        ),
        Paint()..color = accent,
      );
      canvas.restore();
    }
  }

  void _ground(Canvas canvas, double y, [double from = 12, double to = 88]) =>
      canvas.drawLine(
        Offset(from, y),
        Offset(to, y),
        _line(ink.withValues(alpha: 0.55), 1.8),
      );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    _draw(canvas);
    canvas.restore();
  }

  static const _stance = _Man(
    head: Offset(50, 22),
    neck: Offset(47, 33),
    hip: Offset(41, 54),
    armA: (Offset(56, 42), Offset(62, 50)),
    armB: (Offset(55, 46), Offset(60, 53)),
    legA: (Offset(51, 66), Offset(52, 84)),
    legB: (Offset(36, 69), Offset(34, 84)),
  );

  /// Front foot forward, bat swung through.
  static const _drive = _Man(
    head: Offset(51, 20),
    neck: Offset(47, 31),
    hip: Offset(40, 51),
    armA: (Offset(58, 34), Offset(66, 25)),
    armB: (Offset(57, 39), Offset(64, 30)),
    legA: (Offset(56, 61), Offset(59, 82)),
    legB: (Offset(32, 66), Offset(22, 82)),
  );

  /// The leap of a fast bowler, arm high.
  static const _delivery = _Man(
    head: Offset(50, 27),
    neck: Offset(46, 37),
    hip: Offset(43, 57),
    armA: (Offset(52, 22), Offset(50, 7)),
    armB: (Offset(60, 44), Offset(69, 37)),
    legA: (Offset(58, 65), Offset(67, 79)),
    legB: (Offset(36, 72), Offset(24, 84)),
  );

  static const _walking = _Man(
    head: Offset(48, 21),
    neck: Offset(47, 32),
    hip: Offset(46, 54),
    armA: (Offset(56, 42), Offset(62, 50)),
    armB: (Offset(38, 43), Offset(36, 54)),
    legA: (Offset(55, 66), Offset(60, 82)),
    legB: (Offset(42, 69), Offset(33, 82)),
  );

  static const _runner = _Man(
    head: Offset(57, 24),
    neck: Offset(51, 34),
    hip: Offset(42, 52),
    armA: (Offset(60, 43), Offset(70, 46)),
    armB: (Offset(41, 41), Offset(33, 48)),
    legA: (Offset(56, 60), Offset(58, 77)),
    legB: (Offset(33, 66), Offset(18, 66)),
  );

  void _draw(Canvas canvas) {
    switch (art) {
      case CricketArt.bat:
        _man(canvas, _drive, pads: true);
        _bat(canvas, const Offset(64, 30), const Offset(84, 6), ink);
      case CricketArt.bowl:
        _man(canvas, _delivery);
        canvas.drawCircle(const Offset(51, 3), 3.6, Paint()..color = ink);
      case CricketArt.striker:
        _ground(canvas, 90);
        _stumps(canvas, 19, 89, height: 31, gap: 4.6, width: 2.6);
        _man(canvas, _stance, pads: true);
        _bat(canvas, const Offset(59, 47), const Offset(69, 86));
        _ball(canvas, const Offset(85, 77), 3.6);
      case CricketArt.nonStriker:
        _ground(canvas, 90);
        _man(canvas, _runner, pads: true);
        _bat(canvas, const Offset(67, 46), const Offset(88, 68));
        _speed(canvas, const Offset(10, 44), const Offset(24, 40));
      case CricketArt.bowler:
        _ground(canvas, 90);
        _man(canvas, _delivery);
        _ball(canvas, const Offset(51, 5), 4);
        _stumps(canvas, 85, 89, height: 24, gap: 4, width: 2.4);
      case CricketArt.bowled:
        _stumps(
          canvas,
          56,
          84,
          height: 42,
          gap: 11,
          width: 5,
          lean: const [-4, 24, 9],
          bails: false,
        );
        canvas.drawLine(
          const Offset(34, 30),
          const Offset(41, 22),
          _line(accent, 3.4),
        );
        canvas.drawLine(
          const Offset(66, 20),
          const Offset(76, 23),
          _line(accent, 3.4),
        );
        _speed(canvas, const Offset(8, 74), const Offset(26, 67));
        _ball(canvas, const Offset(37, 62), 8);
      case CricketArt.caught:
        _man(
          canvas,
          const _Man(
            head: Offset(50, 38),
            neck: Offset(50, 49),
            hip: Offset(50, 68),
            armA: (Offset(62, 41), Offset(56, 25)),
            armB: (Offset(38, 41), Offset(44, 25)),
            legA: (Offset(59, 78), Offset(61, 92)),
            legB: (Offset(41, 78), Offset(37, 92)),
          ),
        );
        _ball(canvas, const Offset(50, 17), 7);
        _speed(canvas, const Offset(78, 4), const Offset(61, 12));
      case CricketArt.caughtBehind:
        _man(
          canvas,
          const _Man(
            head: Offset(27, 38),
            neck: Offset(28, 50),
            hip: Offset(22, 67),
            armA: (Offset(38, 59), Offset(48, 54)),
            armB: (Offset(37, 63), Offset(47, 58)),
            legA: (Offset(37, 72), Offset(33, 86)),
            legB: (Offset(14, 76), Offset(21, 87)),
          ),
          pads: true,
        );
        _stumps(canvas, 68, 86, height: 30, gap: 4.6, width: 2.8);
        _gloves(canvas, const Offset(51, 54), size: 1.05);
        _ball(canvas, const Offset(52, 50), 4.8);
        _bat(canvas, const Offset(90, 20), const Offset(74, 46), ink);
        _path(
          canvas,
          const [Offset(72, 47), Offset(66, 47), Offset(60, 49)],
          1.5,
          ink.withValues(alpha: 0.75),
        );
      case CricketArt.caughtBowled:
        _man(
          canvas,
          const _Man(
            head: Offset(36, 26),
            neck: Offset(36, 37),
            hip: Offset(31, 57),
            armA: (Offset(47, 43), Offset(57, 37)),
            armB: (Offset(47, 47), Offset(57, 42)),
            legA: (Offset(43, 68), Offset(46, 86)),
            legB: (Offset(25, 71), Offset(16, 85)),
          ),
        );
        _ball(canvas, const Offset(63, 36), 6);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(70, 54), radius: 16),
          -0.7,
          2.6,
          false,
          _line(accent, 3),
        );
        _path(
          canvas,
          const [Offset(67, 65), Offset(61, 69), Offset(67, 75)],
          3,
          accent,
        );
      case CricketArt.runOut:
        _ground(canvas, 84, 6, 94);
        _man(
          canvas,
          const _Man(
            head: Offset(40, 47),
            neck: Offset(31, 55),
            hip: Offset(18, 66),
            armA: (Offset(43, 62), Offset(52, 68)),
            armB: (Offset(36, 67), Offset(41, 77)),
            legA: (Offset(10, 76), Offset(5, 80)),
            legB: (Offset(22, 78), Offset(10, 82)),
          ),
        );
        _bat(canvas, const Offset(50, 67), const Offset(71, 80));
        _stumps(
          canvas,
          83,
          84,
          height: 34,
          gap: 5,
          width: 3,
          lean: const [-16, 6, 20],
          bails: false,
        );
        _flyingBails(canvas, const Offset(66, 40), const Offset(88, 36));
        _ball(canvas, const Offset(79, 30), 4.8);
        _speed(canvas, const Offset(62, 10), const Offset(74, 23));
      case CricketArt.lbw:
        _stumps(canvas, 24, 86, height: 44, gap: 7, width: 3.6);
        // One big pad in front of the stumps.
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            const Rect.fromLTRB(40, 20, 62, 80),
            topLeft: const Radius.circular(10),
            topRight: const Radius.circular(10),
            bottomLeft: const Radius.circular(5),
            bottomRight: const Radius.circular(5),
          ),
          Paint()..color = ink,
        );
        for (final x in const [47.0, 55.0]) {
          canvas.drawLine(Offset(x, 40), Offset(x, 76), _line(_shade(ink), 1.6));
        }
        for (final y in const [35.0, 52.0, 66.0]) {
          canvas.drawLine(Offset(41.5, y), Offset(60.5, y), _line(_shade(ink), 2));
        }
        _path(canvas, const [Offset(43, 86), Offset(68, 86)], 8);
        _ball(canvas, const Offset(69, 48), 7);
        _speed(canvas, const Offset(94, 34), const Offset(79, 42));
      case CricketArt.stumped:
        _ground(canvas, 86, 6, 94);
        _man(
          canvas,
          const _Man(
            head: Offset(20, 34),
            neck: Offset(21, 46),
            hip: Offset(15, 64),
            armA: (Offset(32, 54), Offset(40, 47)),
            armB: (Offset(31, 58), Offset(40, 51)),
            legA: (Offset(29, 71), Offset(26, 84)),
            legB: (Offset(8, 74), Offset(13, 85)),
          ),
          pads: true,
        );
        _stumps(
          canvas,
          55,
          86,
          height: 34,
          gap: 5,
          width: 3,
          lean: const [14, 20, 28],
          bails: false,
        );
        _gloves(canvas, const Offset(45, 48));
        _flyingBails(canvas, const Offset(54, 38), const Offset(70, 40));
        // The crease, and a foot on the wrong side of it.
        canvas.drawLine(
          const Offset(75, 86),
          const Offset(75, 94),
          _line(ink, 2.4),
        );
        _path(canvas, const [Offset(90, 58), Offset(86, 82)], 9.4);
        _path(canvas, const [Offset(84, 84), Offset(92, 84)], 5.4);
      case CricketArt.retiredHurt:
        _man(
          canvas,
          const _Man(
            head: Offset(40, 24),
            neck: Offset(43, 35),
            hip: Offset(41, 56),
            armA: (Offset(54, 45), Offset(50, 57)),
            armB: (Offset(32, 45), Offset(35, 56)),
            legA: (Offset(53, 65), Offset(50, 84)),
            legB: (Offset(36, 70), Offset(33, 84)),
            facing: -1,
          ),
        );
        _path(canvas, const [Offset(52, 60), Offset(51.6, 68)], 9, accent);
        canvas.drawCircle(const Offset(74, 32), 13, Paint()..color = _ballRed);
        canvas.drawLine(
          const Offset(74, 25),
          const Offset(74, 39),
          _line(Colors.white, 4),
        );
        canvas.drawLine(
          const Offset(67, 32),
          const Offset(81, 32),
          _line(Colors.white, 4),
        );
      case CricketArt.mankaded:
        _ground(canvas, 86, 6, 94);
        _man(
          canvas,
          const _Man(
            head: Offset(21, 24),
            neck: Offset(20, 35),
            hip: Offset(17, 56),
            armA: (Offset(31, 43), Offset(41, 48)),
            armB: (Offset(12, 46), Offset(14, 57)),
            legA: (Offset(25, 69), Offset(25, 84)),
            legB: (Offset(12, 70), Offset(8, 84)),
          ),
        );
        _ball(canvas, const Offset(45, 50), 4.4);
        _stumps(
          canvas,
          51,
          86,
          height: 32,
          gap: 4.4,
          width: 2.8,
          lean: const [-2, 7, 14],
          bails: false,
        );
        _flyingBails(canvas, const Offset(50, 40), const Offset(60, 46));
        _man(
          canvas,
          const _Man(
            head: Offset(86, 31),
            neck: Offset(81, 41),
            hip: Offset(75, 59),
            armA: (Offset(88, 50), Offset(93, 56)),
            armB: (Offset(74, 48), Offset(69, 54)),
            legA: (Offset(85, 69), Offset(87, 84)),
            legB: (Offset(71, 72), Offset(65, 82)),
          ),
        );
      case CricketArt.hitWicket:
        _ground(canvas, 86, 6, 94);
        _man(
          canvas,
          const _Man(
            head: Offset(66, 23),
            neck: Offset(64, 34),
            hip: Offset(66, 55),
            armA: (Offset(53, 40), Offset(47, 47)),
            armB: (Offset(55, 44), Offset(49, 51)),
            legA: (Offset(74, 67), Offset(77, 84)),
            legB: (Offset(60, 70), Offset(58, 84)),
          ),
          pads: true,
        );
        _bat(canvas, const Offset(49, 48), const Offset(29, 66), ink);
        _stumps(
          canvas,
          21,
          86,
          height: 34,
          gap: 5.4,
          width: 3.2,
          lean: const [-22, -12, -5],
          bails: false,
        );
        _flyingBails(canvas, const Offset(8, 44), const Offset(22, 40));
      case CricketArt.absent:
        final faint = _line(ink.withValues(alpha: 0.9), 2.4);
        void dashes(Path path) {
          for (final part in path.computeMetrics()) {
            for (var at = 0.0; at < part.length; at += 8) {
              canvas.drawPath(part.extractPath(at, at + 4.6), faint);
            }
          }
        }
        dashes(
          Path()..addOval(
            Rect.fromCircle(center: const Offset(50, 27), radius: 11),
          ),
        );
        dashes(
          Path()
            ..moveTo(28, 86)
            ..lineTo(28, 62)
            ..quadraticBezierTo(28, 44, 50, 44)
            ..quadraticBezierTo(72, 44, 72, 62)
            ..lineTo(72, 86),
        );
        _path(
          canvas,
          const [Offset(43, 58), Offset(57, 73)],
          4.4,
          accent,
        );
        _path(
          canvas,
          const [Offset(57, 58), Offset(43, 73)],
          4.4,
          accent,
        );
      case CricketArt.retiredOut:
        _man(canvas, _walking.shifted(-12, 2));
        _bat(canvas, const Offset(50, 50), const Offset(62, 78));
        _path(
          canvas,
          const [Offset(66, 38), Offset(88, 38)],
          4,
          accent,
        );
        _path(
          canvas,
          const [Offset(80, 29), Offset(89, 38), Offset(80, 47)],
          4,
          accent,
        );
      case CricketArt.hitTwice:
        _bat(canvas, const Offset(22, 14), const Offset(50, 74));
        _ball(canvas, const Offset(66, 62), 7);
        _ball(canvas, const Offset(78, 34), 7);
        for (final (at, angle) in const [
          (Offset(58, 68), 0.5),
          (Offset(68, 41), 0.1),
        ]) {
          canvas.drawArc(
            Rect.fromCircle(center: at, radius: 7),
            math.pi / 2 + angle,
            1.9,
            false,
            _line(ink, 2.2),
          );
        }
        _path(
          canvas,
          const [Offset(68, 53), Offset(74, 44)],
          1.8,
          ink.withValues(alpha: 0.8),
        );
      case CricketArt.obstructing:
        _ground(canvas, 88, 6, 94);
        _man(
          canvas,
          const _Man(
            head: Offset(56, 24),
            neck: Offset(56, 35),
            hip: Offset(56, 57),
            armA: (Offset(69, 35), Offset(80, 26)),
            armB: (Offset(43, 35), Offset(33, 26)),
            legA: (Offset(65, 70), Offset(70, 86)),
            legB: (Offset(47, 70), Offset(42, 86)),
            facing: -1,
          ),
        );
        _ball(canvas, const Offset(29, 50), 5.6);
        _speed(canvas, const Offset(6, 58), const Offset(21, 52));
      case CricketArt.timedOut:
        canvas.drawCircle(const Offset(50, 54), 27, Paint()..color = ink);
        canvas.drawCircle(const Offset(50, 54), 27, _line(accent, 4));
        canvas.drawLine(
          const Offset(50, 20),
          const Offset(50, 25),
          _line(accent, 5),
        );
        canvas.drawLine(
          const Offset(44, 17),
          const Offset(56, 17),
          _line(accent, 4),
        );
        canvas.drawLine(
          const Offset(74, 28),
          const Offset(78, 24),
          _line(accent, 4),
        );
        const hand = Color(0xFF14352A);
        _path(
          canvas,
          const [Offset(50, 37), Offset(50, 54), Offset(61, 61)],
          4,
          hand,
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(50, 54), radius: 20),
          -math.pi / 2,
          2.1,
          false,
          _line(_ballRed, 3.4),
        );
      case CricketArt.retired:
        _man(
          canvas,
          const _Man(
            head: Offset(45, 24),
            neck: Offset(46, 35),
            hip: Offset(46, 57),
            armA: (Offset(57, 27), Offset(63, 14)),
            armB: (Offset(36, 46), Offset(34, 57)),
            legA: (Offset(55, 69), Offset(60, 85)),
            legB: (Offset(42, 72), Offset(33, 85)),
          ),
        );
        _bat(canvas, const Offset(35, 55), const Offset(17, 78));
        // Lifting the helmet to the crowd.
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(66, 10), radius: 7.5),
          math.pi,
          math.pi,
          true,
          Paint()..color = accent,
        );
        canvas.drawLine(
          const Offset(57, 10),
          const Offset(77, 10),
          _line(accent, 2.6),
        );
    }
  }
}

extension on _Man {
  _Man shifted(double dx, double dy) {
    final by = Offset(dx, dy);
    (Offset, Offset) move((Offset, Offset) limb) =>
        (limb.$1 + by, limb.$2 + by);
    return _Man(
      head: head + by,
      neck: neck + by,
      hip: hip + by,
      armA: move(armA),
      armB: move(armB),
      legA: move(legA),
      legB: move(legB),
      facing: facing,
    );
  }
}
