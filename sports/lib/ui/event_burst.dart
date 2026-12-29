import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/api_client.dart';

/// What the big FOUR / SIX / OUT graphic shows.
enum BurstKind {
  four('FOUR', 'Boundary · 4 runs', Color(0xFF00B2FF), Color(0xFF003A6B)),
  six('SIX', 'Maximum · 6 runs', Color(0xFFFFC21A), Color(0xFF7A4A00)),
  wicket('OUT', 'Wicket', Color(0xFFFF2D2D), Color(0xFF5C0000));

  const BurstKind(this.word, this.kicker, this.color, this.deep);
  final String word;
  final String kicker;
  final Color color;
  final Color deep;

  static BurstKind? of(String kind) => switch (kind) {
    'four' => BurstKind.four,
    'six' => BurstKind.six,
    'wicket' => BurstKind.wicket,
    _ => null,
  };
}

class BurstEvent {
  const BurstEvent({
    required this.kind,
    required this.serial,
    required this.player,
    required this.line,
    required this.team,
  });

  final BurstKind kind;

  /// Changes for every new event, so the same kind twice plays twice.
  final int serial;
  final String player;
  final String line;
  final String team;
}

/// Decides when a live score brings a new FOUR, SIX or OUT, with the same
/// rules as the OBS overlay: the ball already on the board when watching
/// starts is not shown, an undo takes the graphic off, and no ball is shown
/// twice.
class BallWatcher {
  String? _matchId;
  int _innings = 0;
  int _number = 0;
  String _id = '';
  bool _started = false;
  final List<String> _shown = [];
  ({int innings, int number})? _playing;
  int _serial = 0;

  /// The event to show for [live], or null. [stop] is true when the ball on
  /// screen was undone.
  ({BurstEvent? show, bool stop}) next(RemoteLive live) {
    final ball = live.lastBall;
    final innings = live.inningsNumber;
    final number = ball?.number ?? 0;
    final id = ball?.id ?? '';
    final first = !_started || _matchId != live.matchId;
    final before = (innings: _innings, number: _number, id: _id);
    _started = true;
    _matchId = live.matchId;
    _innings = innings;
    _number = number;
    _id = id;

    var stop = false;
    final playing = _playing;
    if (playing != null &&
        (innings < playing.innings ||
            (innings == playing.innings && number < playing.number))) {
      _playing = null;
      stop = true;
    }
    if (first || ball == null) return (show: null, stop: stop);
    final kind = BurstKind.of(ball.kind);
    if (kind == null) return (show: null, stop: stop);
    final sameInnings = innings == before.innings;
    final replaced =
        sameInnings && number == before.number && id.isNotEmpty && id != before.id;
    final newer =
        innings > before.innings || (sameInnings && number > before.number) || replaced;
    if (!newer) return (show: null, stop: stop);
    final key = id.isNotEmpty ? id : '$innings:$number';
    if (_shown.contains(key)) return (show: null, stop: stop);
    _shown.add(key);
    if (_shown.length > 50) _shown.removeAt(0);
    _playing = (innings: innings, number: number);
    _serial += 1;
    return (show: _event(kind, ball, live), stop: false);
  }

  BurstEvent _event(BurstKind kind, LiveLastBall ball, RemoteLive live) {
    if (kind == BurstKind.wicket) {
      final figures = '${ball.playerRuns} (${ball.playerBalls})';
      return BurstEvent(
        kind: kind,
        serial: _serial,
        player: _name(ball.playerName, ball.dismissed, ball.batter),
        line: [figures, if (ball.how.isNotEmpty) ball.how].join('  ·  '),
        team: live.bowlingShort,
      );
    }
    final bits = ['${ball.playerRuns}* (${ball.playerBalls})'];
    if (ball.playerFours > 0) bits.add('4s ${ball.playerFours}');
    if (ball.playerSixes > 0) bits.add('6s ${ball.playerSixes}');
    return BurstEvent(
      kind: kind,
      serial: _serial,
      player: _name(ball.playerName, ball.batter, ''),
      line: bits.join('  ·  '),
      team: live.battingShort,
    );
  }

  static String _name(String a, String b, String c) =>
      a.isNotEmpty ? a : (b.isNotEmpty ? b : c);
}

/// Broadcast-style FOUR / SIX / OUT over the camera picture. Plays once each
/// time [event] gets a new serial, and clears at once when it becomes null.
class EventBurst extends StatefulWidget {
  const EventBurst({super.key, required this.event, this.onDone});

  final BurstEvent? event;
  final VoidCallback? onDone;

  @override
  State<EventBurst> createState() => _EventBurstState();
}

class _EventBurstState extends State<EventBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone?.call();
    });
  List<_Spark> _sparks = const [];

  @override
  void initState() {
    super.initState();
    _play();
  }

  @override
  void didUpdateWidget(covariant EventBurst old) {
    super.didUpdateWidget(old);
    if (widget.event == null) {
      _c.stop();
      _c.value = 0;
    } else if (widget.event!.serial != old.event?.serial) {
      _play();
    }
  }

  void _play() {
    final event = widget.event;
    if (event == null) return;
    final random = math.Random(event.serial * 7919 + event.kind.index);
    _sparks = [
      for (var i = 0; i < (event.kind == BurstKind.six ? 40 : 28); i++)
        _Spark(
          angle: event.kind == BurstKind.four
              ? (random.nextDouble() - 0.5) * 0.9
              : random.nextDouble() * math.pi * 2,
          reach: 0.35 + random.nextDouble() * 0.55,
          size: 2.5 + random.nextDouble() * 5,
          delay: random.nextDouble() * 0.12,
          white: i % 3 == 0,
        ),
    ];
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  // Parts of the timeline, 0..1.
  static double _span(double t, double from, double to, [Curve curve = Curves.linear]) {
    if (t <= from) return 0;
    if (t >= to) return 1;
    return curve.transform((t - from) / (to - from));
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    if (event == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: _c,
          builder: (context, _) => _frame(event, box.biggest, _c.value),
        ),
      ),
    );
  }

  Widget _frame(BurstEvent event, Size size, double t) {
    if (t == 0 || t >= 1) return const SizedBox.shrink();
    final kind = event.kind;
    final exit = _span(t, 0.88, 1);
    final fade = 1 - exit;
    final h = size.height;
    final wordSize = (h * 0.26).clamp(60.0, 220.0);
    final centre = Offset(size.width / 2, h * 0.42);

    // The word: SIX slams in, FOUR slides in, OUT stamps down.
    final enter = _span(t, 0, 0.12, Curves.easeOutBack);
    double scale = 1;
    double dx = 0;
    double angle = 0;
    switch (kind) {
      case BurstKind.six:
        scale = 3 - 2 * enter + 0.05 * _span(t, 0.12, 0.88);
      case BurstKind.four:
        dx = (1 - enter) * -size.width * 0.8 + exit * size.width * 0.6;
      case BurstKind.wicket:
        scale = 2.4 - 1.4 * enter;
        angle = -0.08;
    }
    final shake = kind == BurstKind.four
        ? 0.0
        : math.sin(_span(t, 0.08, 0.2) * math.pi * 6) * (1 - _span(t, 0.08, 0.2)) * 10;

    final slabIn = _span(t, 0, 0.14, Curves.easeOutCubic);
    final cardIn = _span(t, 0.16, 0.3, Curves.easeOutCubic);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Flash and vignette.
        Positioned.fill(
          child: Opacity(
            opacity: (1 - _span(t, 0.02, 0.16)) * 0.7 * (t < 0.02 ? t / 0.02 : 1),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, centre.dy / h * 2 - 1),
                  radius: 0.8,
                  colors: [Colors.white, kind.color.withValues(alpha: 0.6), Colors.transparent],
                  stops: const [0, 0.35, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Opacity(
            opacity: fade * _span(t, 0, 0.06),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 1.1,
                  colors: [
                    Colors.transparent,
                    (kind == BurstKind.wicket ? const Color(0xFF460000) : Colors.black).withValues(alpha: 0.6),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Rays, rings and sparks.
        Positioned.fill(
          child: CustomPaint(
            painter: _FxPainter(
              kind: kind,
              t: t,
              centre: centre,
              sparks: _sparks,
              fade: fade,
            ),
          ),
        ),
        // Colour slabs behind the word.
        Positioned(
          left: 0,
          right: 0,
          top: centre.dy - wordSize * 0.42,
          height: wordSize * 0.84,
          child: Opacity(
            opacity: fade,
            child: Transform.translate(
              offset: Offset((1 - slabIn) * -size.width, 0),
              child: Transform(
                transform: Matrix4.skewX(-0.35),
                alignment: Alignment.center,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        kind.deep.withValues(alpha: 0.95),
                        kind.color.withValues(alpha: 0.95),
                        Colors.transparent,
                      ],
                      stops: const [0, 0.3, 0.7, 1],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // The word.
        Positioned(
          left: 0,
          right: 0,
          top: centre.dy - wordSize * 0.62,
          child: Opacity(
            opacity: fade * _span(t, 0, 0.04),
            child: Transform.translate(
              offset: Offset(dx + shake, kind == BurstKind.wicket ? exit * 30 : 0),
              child: Transform.rotate(
                angle: angle,
                child: Transform.scale(
                  scale: scale,
                  child: Center(child: _word(kind, wordSize)),
                ),
              ),
            ),
          ),
        ),
        // Player card.
        Positioned(
          left: 0,
          right: 0,
          top: centre.dy + wordSize * 0.5,
          child: Opacity(
            opacity: fade * cardIn,
            child: Transform.translate(
              offset: Offset(0, (1 - cardIn) * 40),
              child: Center(child: _card(event, h)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _word(BurstKind kind, double size) {
    final style = TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w900,
      fontStyle: FontStyle.italic,
      letterSpacing: size * 0.02,
      height: 1,
    );
    return Stack(
      children: [
        // Depth behind the letters.
        Transform.translate(
          offset: Offset(0, size * 0.04),
          child: Text(kind.word, style: style.copyWith(color: kind.deep)),
        ),
        ShaderMask(
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Colors.white, kind.color, kind.deep],
            stops: const [0, 0.4, 0.68, 1],
          ).createShader(rect),
          child: Text(
            kind.word,
            style: style.copyWith(
              color: Colors.white,
              shadows: [Shadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 18, offset: const Offset(0, 8))],
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(BurstEvent event, double h) {
    final kind = event.kind;
    final big = (h * 0.07).clamp(16.0, 40.0);
    return Container(
      constraints: BoxConstraints(maxWidth: h * 1.4),
      decoration: BoxDecoration(
        color: const Color(0xF20A0E14),
        border: Border(
          left: BorderSide(color: kind.color, width: 5),
          bottom: BorderSide(color: kind.color, width: 2.5),
        ),
        boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 12))],
      ),
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (event.team.isNotEmpty)
              Container(
                padding: EdgeInsets.symmetric(horizontal: big * 0.5),
                alignment: Alignment.center,
                color: kind.deep,
                child: Text(
                  event.team.length > 4 ? event.team.substring(0, 4) : event.team,
                  style: TextStyle(color: Colors.white, fontSize: big * 0.6, fontWeight: FontWeight.w900),
                ),
              ),
            Flexible(
              child: Padding(
                padding: EdgeInsets.fromLTRB(big * 0.5, big * 0.25, big * 0.7, big * 0.3),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind.kicker.toUpperCase(),
                      style: TextStyle(
                        color: kind.color,
                        fontSize: big * 0.3,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.4,
                      ),
                    ),
                    Text(
                      event.player.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: big,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                    if (event.line.isNotEmpty)
                      Text(
                        event.line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: big * 0.38,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Spark {
  const _Spark({
    required this.angle,
    required this.reach,
    required this.size,
    required this.delay,
    required this.white,
  });

  final double angle;
  final double reach;
  final double size;
  final double delay;
  final bool white;
}

class _FxPainter extends CustomPainter {
  _FxPainter({
    required this.kind,
    required this.t,
    required this.centre,
    required this.sparks,
    required this.fade,
  });

  final BurstKind kind;
  final double t;
  final Offset centre;
  final List<_Spark> sparks;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    final reach = size.longestSide * 0.6;
    // Light rays for a SIX.
    if (kind == BurstKind.six) {
      final rays = Paint()..color = kind.color.withValues(alpha: 0.28 * fade);
      final turn = t * 0.6;
      for (var i = 0; i < 18; i++) {
        final a = i / 18 * math.pi * 2 + turn;
        final path = Path()
          ..moveTo(centre.dx, centre.dy)
          ..lineTo(centre.dx + math.cos(a - 0.05) * reach, centre.dy + math.sin(a - 0.05) * reach)
          ..lineTo(centre.dx + math.cos(a + 0.05) * reach, centre.dy + math.sin(a + 0.05) * reach)
          ..close();
        canvas.drawPath(path, rays);
      }
    }
    // Speed lines for a FOUR.
    if (kind == BurstKind.four && t < 0.4) {
      final p = t / 0.4;
      final line = Paint()..strokeCap = StrokeCap.round;
      for (var i = 0; i < 9; i++) {
        final y = size.height * (0.15 + i * 0.08);
        final x = (p * 2.2 - 0.6 + (i % 3) * 0.12) * size.width;
        line
          ..color = Colors.white.withValues(alpha: 0.55 * (1 - p))
          ..strokeWidth = 2.0 + (i % 4) * 2;
        canvas.drawLine(Offset(x - size.width * 0.35, y), Offset(x, y), line);
      }
    }
    // Shock rings.
    for (var r = 0; r < 3; r++) {
      final p = ((t - 0.03 - r * 0.05) / 0.3).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * (1 - p) + 1
        ..color = (r == 1 ? Colors.white : kind.color).withValues(alpha: (1 - p) * 0.9);
      canvas.drawCircle(centre, 30 + p * reach * 0.8, ring);
    }
    // Sparks.
    for (final s in sparks) {
      final p = ((t - 0.03 - s.delay) / 0.35).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final eased = Curves.easeOutCubic.transform(p);
      final dir = kind == BurstKind.four ? Offset(math.cos(s.angle), math.sin(s.angle)) : Offset(math.cos(s.angle), math.sin(s.angle) * 0.62);
      final at = centre + dir * (s.reach * reach * eased);
      final paint = Paint()..color = (s.white ? Colors.white : kind.color).withValues(alpha: 1 - p);
      canvas.drawCircle(at, s.size * (1 - p * 0.6), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FxPainter old) => old.t != t || old.kind != kind;
}
