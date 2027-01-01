import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'coin_sound.dart';
import 'theme.dart';

enum CoinSide {
  heads("It's heads"),
  tails("It's tails");

  const CoinSide(this.label);
  final String label;
}

/// The ActiScore coin. It shows both sides when the page opens, and flies and
/// lands on a side nobody knows beforehand when it is tapped.
class TossCoin extends StatefulWidget {
  const TossCoin({
    super.key,
    required this.onFlip,
    required this.onLanded,
    this.size = 116,
    this.random,
  });

  final VoidCallback onFlip;
  final ValueChanged<CoinSide> onLanded;
  final double size;

  /// Tests decide how it lands.
  final math.Random? random;

  @override
  State<TossCoin> createState() => _TossCoinState();
}

class _TossCoinState extends State<TossCoin> with TickerProviderStateMixin {
  late final math.Random _random = widget.random ?? math.Random();

  // Rest, once round to the tails, a look at it, and back to the heads.
  late final AnimationController _hello = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1550),
  );
  late final Animation<double> _turn = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0), weight: 500),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: math.pi,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 450,
    ),
    TweenSequenceItem(tween: ConstantTween(math.pi), weight: 200),
    TweenSequenceItem(
      tween: Tween(
        begin: math.pi,
        end: math.pi * 2,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 400,
    ),
  ]).animate(_hello);

  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  CoinSide _side = CoinSide.heads;
  int _halfTurns = 0;
  bool _pressed = false;

  static const _heads = RepaintBoundary(
    child: CustomPaint(painter: _CoinPainter(heads: true)),
  );
  static const _tails = RepaintBoundary(
    child: CustomPaint(painter: _CoinPainter(heads: false)),
  );

  @override
  void initState() {
    super.initState();
    unawaited(CoinSound.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hello.status == AnimationStatus.dismissed &&
        !MediaQuery.disableAnimationsOf(context)) {
      _hello.forward();
    }
  }

  @override
  void dispose() {
    _hello.dispose();
    _flight.dispose();
    super.dispose();
  }

  Future<void> _flip() async {
    if (_flight.isAnimating) return;
    _hello.value = 1;
    final next = _random.nextBool() ? CoinSide.heads : CoinSide.tails;
    widget.onFlip();
    unawaited(CoinSound.play());
    unawaited(HapticFeedback.mediumImpact());
    setState(() => _halfTurns = next == _side ? 14 : 15);
    if (!MediaQuery.disableAnimationsOf(context)) {
      await _flight.forward(from: 0);
    }
    if (!mounted) return;
    setState(() {
      _side = next;
      _halfTurns = 0;
      _flight.value = 0;
    });
    unawaited(HapticFeedback.heavyImpact());
    widget.onLanded(next);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Coin. Tap to flip.',
    child: GestureDetector(
      key: const Key('toss-coin'),
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: _flip,
      child: AnimatedBuilder(
        animation: Listenable.merge([_hello, _flight]),
        builder: (context, _) {
          final t = _flight.value;
          final start = _side == CoinSide.heads ? 0.0 : math.pi;
          final spin = start + _halfTurns * math.pi * t;
          final turn = _hello.isAnimating ? _turn.value : 0.0;
          final angle = spin + turn;
          final up = t < 0.5
              ? Curves.easeOut.transform(t * 2)
              : Curves.easeOut.transform((1 - t) * 2);
          final tails = math.cos(angle) < 0;
          // The coin is darker while its edge points at us.
          final dark = (1 - math.cos(angle).abs()) * 0.55 + (_pressed ? 0.3 : 0);
          final matrix = Matrix4.identity()..setEntry(3, 2, 0.0012);
          if (turn != 0) {
            matrix.rotateY(turn);
          } else {
            matrix.rotateX(spin);
          }
          // The back of the coin would be mirrored: turn it once more.
          if (tails) {
            turn != 0 ? matrix.rotateY(math.pi) : matrix.rotateX(math.pi);
          }
          return Transform.translate(
            offset: Offset(0, -widget.size * 0.4 * up),
            child: SizedBox.square(
              dimension: widget.size,
              child: Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 12,
                        offset: Offset(0, 5),
                      ),
                    ],
                  ),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: dark.clamp(0, 1)),
                    ),
                    child: tails ? _tails : _heads,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// One side, struck in dark steel: the ActiScore sign, or the pitch.
class _CoinPainter extends CustomPainter {
  const _CoinPainter({required this.heads});

  final bool heads;

  @override
  bool shouldRepaint(_CoinPainter old) => old.heads != heads;

  static const _light = Color(0xFF8B8F93);
  static const _dark = Color(0xFF1C1F22);

  Paint _steel(Rect rect, List<Color> colors) => Paint()
    ..shader = LinearGradient(
      begin: const Alignment(-0.35, -1),
      end: const Alignment(0.35, 1),
      colors: colors,
    ).createShader(rect);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200);
    const center = Offset(100, 100);
    Rect round(double r) => Rect.fromCircle(center: center, radius: r);

    // Rim, edge and face.
    canvas.drawCircle(
      center,
      100,
      _steel(round(100), const [Color(0xFFA9ADB0), Color(0xFF15181A)]),
    );
    canvas.drawCircle(
      center,
      96,
      _steel(round(96), const [Color(0xFF2B2F32), Color(0xFF6C7073)]),
    );
    canvas.drawCircle(
      center,
      93,
      _steel(round(93), const [
        Color(0xFF7C8084),
        Color(0xFF4B4F53),
        Color(0xFF2A2D30),
      ]),
    );
    // A ring of small dashes inside the rim.
    for (var i = 0; i < 72; i++) {
      final angle = i * math.pi / 36;
      canvas.drawArc(
        round(88),
        angle,
        math.pi / 62,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = i.isEven ? const Color(0xCC16191B) : const Color(0x55D8DCDF),
      );
    }

    // The sunken field with the emblem.
    canvas.drawCircle(
      center,
      59,
      _steel(round(59), const [Color(0xFF17191B), Color(0xFF85898C)]),
    );
    canvas.drawCircle(
      center,
      57,
      _steel(round(57), const [
        Color(0xFF5B5F63),
        Color(0xFF45494C),
        Color(0xFF34373A),
      ]),
    );

    final words = heads ? 'ACTISCORE' : 'SCORE EVERY BALL';
    _around(canvas, words, left: true);
    _around(canvas, words, left: false);
    _letter(canvas, heads ? 'H' : 'T', const Offset(100, 26));
    _letter(canvas, heads ? 'H' : 'T', const Offset(100, 174));

    heads ? _sign(canvas) : _pitch(canvas);

    // Light falls on it from above.
    canvas.drawCircle(
      center,
      93,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.75),
          radius: 1.1,
          colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)],
        ).createShader(round(93)),
    );
    canvas.restore();
  }

  TextPainter _glyph(String text, double size, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: AppFonts.display,
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  )..layout();

  /// Struck letters: a dark one with light under it.
  void _letter(Canvas canvas, String text, Offset at) {
    for (final (color, off) in const [
      (Color(0x77E6EAED), Offset(0, 1.2)),
      (Color(0xFF0E1012), Offset.zero),
    ]) {
      final glyph = _glyph(text, 21, color);
      glyph.paint(
        canvas,
        at + off - Offset(glyph.width / 2, glyph.height / 2),
      );
      glyph.dispose();
    }
  }

  /// The words along the ring: read upwards on the left side and downwards on
  /// the right side.
  void _around(Canvas canvas, String text, {required bool left}) {
    final size = text.length > 10 ? 12.5 : 18.0;
    final gap = text.length > 10 ? 0.6 : 3.2;
    const radius = 73.5;
    final letters = [
      for (final letter in text.split('')) _glyph(letter, size, _dark),
    ];
    final whole =
        letters.fold<double>(0, (sum, l) => sum + l.width + gap) - gap;
    // Angle from the top, clockwise.
    var angle = (left ? -math.pi / 2 : math.pi / 2) - whole / radius / 2;
    for (var i = 0; i < letters.length; i++) {
      final width = letters[i].width;
      final middle = angle + width / radius / 2;
      canvas.save();
      canvas.translate(100, 100);
      canvas.rotate(middle);
      for (final (color, dy) in const [
        (Color(0x66E6EAED), 1.0),
        (Color(0xFF121416), 0.0),
      ]) {
        final glyph = _glyph(text[i], size, color);
        glyph.paint(
          canvas,
          Offset(-width / 2, -radius - glyph.height / 2 + dy),
        );
        glyph.dispose();
      }
      canvas.restore();
      angle += (width + gap) / radius;
    }
    for (final letter in letters) {
      letter.dispose();
    }
  }

  void _raised(Canvas canvas, Path path, List<Color> colors) {
    canvas.drawPath(
      path.shift(const Offset(0, 1.8)),
      Paint()
        ..color = const Color(0xCC0B0D0E)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
    );
    canvas.drawPath(path.shift(const Offset(0, -0.9)), Paint()..color = _light);
    canvas.drawPath(path, _steel(path.getBounds(), colors));
  }

  /// The ActiScore sign: an A and the stroke that flies through it.
  void _sign(Canvas canvas) {
    Path placed(Path path) => path.transform(
      (Matrix4.identity()
            ..translateByDouble(100, 99, 0, 1)
            ..scaleByDouble(0.315, 0.315, 1, 1)
            ..translateByDouble(-238, -262, 0, 1))
          .storage,
    );
    final letter = Path()
      ..moveTo(136, 317)
      ..lineTo(255, 163)
      ..quadraticBezierTo(259, 158, 266, 158)
      ..lineTo(277, 158)
      ..quadraticBezierTo(284, 158, 287, 164)
      ..lineTo(314, 217)
      ..quadraticBezierTo(294, 222, 277, 229)
      ..lineTo(266, 209)
      ..lineTo(242, 245)
      ..quadraticBezierTo(186, 274, 136, 317)
      ..close()
      ..moveTo(293, 268)
      ..quadraticBezierTo(316, 262, 340, 259)
      ..lineTo(368, 313)
      ..lineTo(313, 313)
      ..close();
    final stroke = Path()
      ..moveTo(91, 370)
      ..cubicTo(150, 302, 250, 216, 386, 214)
      ..lineTo(371, 260)
      ..lineTo(368, 248)
      ..cubicTo(300, 250, 236, 276, 206, 308)
      ..quadraticBezierTo(199, 317, 188, 318)
      ..cubicTo(150, 327, 118, 346, 91, 370)
      ..close();
    _raised(canvas, placed(letter), const [
      Color(0xFF383C3F),
      Color(0xFF17191B),
    ]);
    _raised(canvas, placed(stroke), const [
      Color(0xFF8D9195),
      Color(0xFF53575B),
    ]);
  }

  /// A pitch seen from the bowler's end, with stumps at both ends.
  void _pitch(Canvas canvas) {
    _raised(
      canvas,
      Path()..addPolygon(const [
        Offset(82, 74),
        Offset(118, 74),
        Offset(137, 128),
        Offset(63, 128),
      ], true),
      const [Color(0xFF3A3E41), Color(0xFF191B1D)],
    );
    final line = Paint()
      ..color = const Color(0xFF8D9195)
      ..strokeWidth = 1.6;
    canvas.drawLine(const Offset(77, 88), const Offset(123, 88), line);
    canvas.drawLine(const Offset(67, 117), const Offset(133, 117), line);
    final stump = Paint()
      ..color = const Color(0xFFB2B6B9)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    for (final dx in const [-5.0, 0.0, 5.0]) {
      canvas.drawLine(
        Offset(100 + dx, 124),
        Offset(100 + dx, 104),
        stump,
      );
      canvas.drawLine(
        Offset(100 + dx * 0.55, 79),
        Offset(100 + dx * 0.55, 69),
        stump..strokeWidth = 1.5,
      );
      stump.strokeWidth = 2.6;
    }
  }
}
