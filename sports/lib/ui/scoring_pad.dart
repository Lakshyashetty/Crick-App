import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/match_details.dart';
import '../data/models.dart';
import '../domain/scoring_engine.dart';
import 'cricket_art.dart';
import 'theme.dart';

/// The keys under the score. What a key does is up to the page.
enum PadKey { dot, one, two, three, four, six, undo, more, out, wide, noBall, bye, legBye }

/// Runs on the left, undo and out on the right, the extras below.
class ScoringPad extends StatelessWidget {
  const ScoringPad({
    super.key,
    required this.onKey,
    this.canScore = true,
    this.canUndo = true,
    this.height = 264,
  });

  final ValueChanged<PadKey> onKey;
  final bool canScore;
  final bool canUndo;
  final double height;

  @override
  Widget build(BuildContext context) {
    final look = Appearance.palette;
    final white = look.card;
    final side = Color.lerp(look.card, look.bg, look.isDark ? 0.55 : 0.75)!;
    final low = look.elevated;
    final row = height / 3.6;

    Widget key(
      PadKey key,
      String label, {
      String? under,
      required Color color,
      Color? ink,
      double size = 19,
      FontWeight weight = FontWeight.w600,
    }) {
      final on = key == PadKey.undo ? canUndo : canScore;
      return Expanded(
        child: Semantics(
          button: true,
          enabled: on,
          child: Material(
            color: color,
            child: InkWell(
              key: Key('pad-${key.name}'),
              onTap: on
                  ? () {
                      HapticFeedback.selectionClick();
                      onKey(key);
                    }
                  : null,
              child: Center(
                child: Opacity(
                  opacity: on ? 1 : 0.35,
                  child: FittedBox(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: size,
                            fontWeight: weight,
                            color: ink ?? look.text,
                          ),
                        ),
                        if (under != null)
                          Text(
                            under,
                            style: TextStyle(fontSize: 11, color: look.muted),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final line = SizedBox(width: 1, child: ColoredBox(color: look.hairline));
    final across = SizedBox(height: 1, child: ColoredBox(color: look.hairline));
    Widget keys(double height, List<Widget> children) => SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) line,
            child,
          ],
        ],
      ),
    );

    return ColoredBox(
      color: white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: row * 2.6 + 1,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    children: [
                      keys(row * 1.3, [
                        key(PadKey.dot, '0', color: white),
                        key(PadKey.one, '1', color: white),
                        key(PadKey.two, '2', color: white),
                      ]),
                      across,
                      keys(row * 1.3, [
                        key(PadKey.three, '3', color: white),
                        key(PadKey.four, '4', under: 'Four', color: white),
                        key(PadKey.six, '6', under: 'Six', color: white),
                      ]),
                    ],
                  ),
                ),
                line,
                Expanded(
                  child: Column(
                    children: [
                      key(
                        PadKey.undo,
                        'UNDO',
                        size: 14.5,
                        weight: FontWeight.w800,
                        color: side,
                        ink: look.accent,
                      ),
                      across,
                      key(PadKey.more, '5, 7', size: 15.5, color: side),
                      across,
                      key(
                        PadKey.out,
                        'OUT',
                        size: 15.5,
                        weight: FontWeight.w800,
                        color: side,
                        ink: look.red,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          across,
          keys(row, [
            for (final (pad, label) in const [
              (PadKey.wide, 'WD'),
              (PadKey.noBall, 'NB'),
              (PadKey.bye, 'BYE'),
              (PadKey.legBye, 'LB'),
            ])
              key(pad, label, size: 15.5, color: low),
          ]),
        ],
      ),
    );
  }
}

/// Grey bar under the keys: a swipe or a tap opens more.
class ShortcutsBar extends StatelessWidget {
  const ShortcutsBar({super.key, required this.onTap, this.synced = false});

  final VoidCallback onTap;

  /// Shows that the last ball is on the server.
  final bool synced;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    alignment: Alignment.topCenter,
    children: [
      GestureDetector(
        onVerticalDragEnd: (drag) {
          if ((drag.primaryVelocity ?? 0) < 0) onTap();
        },
        child: Material(
          color: const Color(0xFF6E7378),
          child: InkWell(
            onTap: onTap,
            child: const SizedBox(
              height: 34,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Scoring Shortcuts',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(width: 6),
                  Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      Positioned(
        top: -17,
        child: IgnorePointer(
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: synced ? 1 : 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.neon,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                'Synced',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.onNeon,
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// One ball of an over: white for runs, orange for a four, green for a six,
/// red for an out.
class BallDot extends StatelessWidget {
  const BallDot(this.ball, {super.key, this.size = 38, this.onTap});

  final BallEvent ball;
  final double size;
  final VoidCallback? onTap;

  static const four = Color(0xFFFF9F1C);
  static const six = Color(0xFF9BCB2C);
  static const out = Color(0xFFD93025);

  @override
  Widget build(BuildContext context) {
    final back = ball.countsAsWicket
        ? out
        : ball.isSix
        ? six
        : ball.isFour
        ? four
        : Colors.white;
    final text = ball.display;
    return Semantics(
      button: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: back,
            shape: BoxShape.circle,
            border: back == Colors.white
                ? Border.all(color: const Color(0x33000000))
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              style: TextStyle(
                fontSize: size * (text.length > 2 ? 0.28 : 0.36),
                fontWeight: FontWeight.w800,
                color: back == out ? Colors.white : const Color(0xFF15181C),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Somebody in the middle, as the head of the scoring page shows them.
typedef HeadPlayer = ({String? id, String name, String figures, bool canReplace});

/// The dark upper half of the scoring page, over a picture of a ground.
class ScoringHead extends StatelessWidget {
  const ScoringHead({
    super.key,
    required this.state,
    required this.teamName,
    required this.overs,
    required this.line,
    required this.matchId,
    required this.striker,
    required this.nonStriker,
    required this.bowler,
    required this.balls,
    required this.side,
    required this.onSide,
    required this.onBack,
    required this.onShare,
    required this.onSettings,
    required this.onReplace,
    required this.onSwap,
    required this.onBowler,
    required this.onCopy,
    required this.onBall,
    this.chips = const [],
    this.notice,
  });

  final InningsState state;
  final String teamName;
  final int overs;

  /// "X won the toss ..." or what the chase needs.
  final String line;
  final String matchId;
  final HeadPlayer striker;
  final HeadPlayer? nonStriker;
  final HeadPlayer bowler;
  final List<BallEvent> balls;

  /// Null hides the three buttons: a ball of this over was bowled already.
  final BowlingSide? side;
  final ValueChanged<BowlingSide>? onSide;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onSettings;
  final ValueChanged<String> onReplace;
  final VoidCallback onSwap;
  final VoidCallback onBowler;
  final VoidCallback onCopy;
  final ValueChanged<BallEvent> onBall;

  /// Small facts under the score: "CRR 6.2".
  final List<Widget> chips;

  /// Balls that wait on this phone, a break.
  final Widget? notice;

  static const _soft = Color(0xB3FFFFFF);
  static const _line = Color(0x33FFFFFF);

  /// The neon itself: this part is dark in every look.
  static Color get _neon => AppColors.neon;

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xFF101214),
        image: DecorationImage(
          image: AssetImage('assets/match/ground.webp'),
          fit: BoxFit.cover,
          alignment: Alignment.bottomCenter,
        ),
      ),
      child: Column(
        children: [
          SizedBox(height: MediaQuery.paddingOf(context).top),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Row(
              children: [
                _round(Icons.arrow_back_ios_new_rounded, 'Back', onBack),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    teamName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _round(Icons.ios_share_rounded, 'Share', onShare),
                const SizedBox(width: 10),
                _round(Icons.settings_outlined, 'Settings', onSettings),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              // Smaller on a small phone: the score is never cut off.
              builder: (context, box) => Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Container(
                    width: box.maxWidth,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (notice != null) ...[
                          notice!,
                          const SizedBox(height: 10),
                        ],
                        Text.rich(
                          TextSpan(
                            text: '${state.runs}/${state.wickets}',
                            style: const TextStyle(
                              fontFamily: AppFonts.display,
                              fontSize: 40,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                            children: [
                              TextSpan(
                                text: ' (${state.oversText}/$overs)',
                                style: const TextStyle(
                                  fontFamily: AppFonts.body,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: _soft,
                                ),
                              ),
                            ],
                          ),
                          key: const Key('score'),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          line,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: Colors.white,
                          ),
                        ),
                        if (chips.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 9),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 7,
                              runSpacing: 6,
                              children: chips,
                            ),
                          ),
                        if (box.maxHeight > 130) InkWell(
                          onTap: onCopy,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Match ID: $matchId',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: _soft,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.copy_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(
            height: 1,
            width: double.infinity,
            child: ColoredBox(color: _line),
          ),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _batter(striker, onStrike: true)),
                const SizedBox(width: 1, child: ColoredBox(color: _line)),
                Expanded(
                  child: nonStriker == null
                      ? const SizedBox()
                      : _batter(nonStriker!, onStrike: false),
                ),
              ],
            ),
          ),
          Container(
            color: const Color(0xCC26292C),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              children: [
                InkWell(
                  onTap: onBowler,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.sports_baseball_rounded,
                        size: 17,
                        color: _soft,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          bowler.name.isEmpty ? 'Choose bowler' : bowler.name,
                          key: const Key('bowler'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      StumpsIcon(side: side, color: _neon),
                      const Spacer(),
                      const SizedBox(width: 8),
                      Text(
                        bowler.figures,
                        style: const TextStyle(fontSize: 13, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: onSide == null ? 40 : 46 + text.scale(18),
                  child: onSide == null ? _over() : _sides(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _round(IconData icon, String tip, VoidCallback onTap) => Tooltip(
    message: tip,
    child: Material(
      color: const Color(0x59C9CDD1),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: 40,
          child: Icon(icon, size: 19, color: Colors.white),
        ),
      ),
    ),
  );

  Widget _batter(HeadPlayer player, {required bool onStrike}) {
    final ink = onStrike ? _neon : Colors.white;
    return InkWell(
      key: Key(onStrike ? 'striker' : 'non-striker'),
      // A tap on the other batter changes ends.
      onTap: onStrike ? null : onSwap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Opacity(
              opacity: onStrike ? 1 : 0.55,
              child: CricketPicture(
                CricketArt.bat,
                size: 20,
                ink: ink,
                accent: ink,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    player.name.isEmpty ? '—' : player.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (player.canReplace && player.id != null)
                    GestureDetector(
                      onTap: () => onReplace(player.id!),
                      child: Text(
                        'Replace',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _neon,
                          decoration: TextDecoration.underline,
                          decorationColor: _neon,
                        ),
                      ),
                    )
                  else
                    Text(
                      player.figures,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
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

  Widget _over() => ListView.separated(
    scrollDirection: Axis.horizontal,
    reverse: balls.length > 6,
    itemCount: balls.length,
    separatorBuilder: (_, _) => const SizedBox(width: 8),
    itemBuilder: (_, i) {
      final ball = balls[balls.length > 6 ? balls.length - 1 - i : i];
      return Center(child: BallDot(ball, onTap: () => onBall(ball)));
    },
  );

  Widget _sides() => Row(
    children: [
      for (final option in BowlingSide.values)
        Expanded(
          child: InkWell(
            key: Key('side-${option.name}'),
            onTap: () => onSide!(option),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: side == option ? _neon : const Color(0x80FFFFFF),
                      width: side == option ? 1.8 : 1,
                    ),
                  ),
                  child: StumpsIcon(
                    side: option,
                    color: side == option ? _neon : Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Flexible(
                  child: FittedBox(
                    child: Text(
                      option.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: side == option ? _neon : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

/// Three stumps; the ones on the bowler's side are filled.
class StumpsIcon extends StatelessWidget {
  const StumpsIcon({super.key, required this.color, this.side});

  final Color color;
  final BowlingSide? side;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(17, 20),
    painter: _StumpsPainter(color, side),
  );
}

class _StumpsPainter extends CustomPainter {
  const _StumpsPainter(this.color, this.side);

  final Color color;
  final BowlingSide? side;

  @override
  bool shouldRepaint(_StumpsPainter old) =>
      old.color != color || old.side != side;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    for (var i = 0; i < 3; i++) {
      final filled = switch (side) {
        null || BowlingSide.between => true,
        BowlingSide.over => i < 2,
        BowlingSide.round => i > 0,
      };
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * (0.08 + 0.32 * i), h * 0.16, w * 0.2, h * 0.82),
        Radius.circular(w * 0.08),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..color = color
          ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    canvas.drawLine(
      Offset(w * 0.1, h * 0.06),
      Offset(w * 0.9, h * 0.06),
      Paint()
        ..color = color
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }
}
