import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/ui/event_burst.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

RemoteLive _live(int number, String kind, {String id = '', int innings = 1, String match = 'm1'}) =>
    RemoteLive(
      matchId: match,
      teamA: 'Alpha',
      teamB: 'Bravo',
      battingTeamId: 'a',
      runs: 10,
      wickets: 0,
      overs: '1.$number',
      runRate: 8,
      inningsNumber: innings,
      battingShort: 'ALP',
      bowlingShort: 'BRA',
      lastBall: number == 0
          ? null
          : LiveLastBall(
              id: id.isEmpty ? 'e$number' : id,
              number: number,
              kind: kind,
              batter: 'Bala',
              dismissed: kind == 'wicket' ? 'Bala' : '',
              how: kind == 'wicket' ? 'c Shawn b Chirag' : '',
              playerName: 'Bala',
              playerRuns: 12,
              playerBalls: 7,
              playerFours: 1,
              playerSixes: 1,
            ),
    );

void main() {
  test('FOUR, SIX and OUT show once per new ball, like the OBS overlay', () {
    final watcher = BallWatcher();
    expect(watcher.next(_live(3, 'four')).show, isNull, reason: 'already on the board');

    final four = watcher.next(_live(4, 'four')).show!;
    expect(four.kind, BurstKind.four);
    expect(four.player, 'Bala');
    expect(four.line, '12* (7)  ·  4s 1  ·  6s 1');
    expect(four.team, 'ALP');
    expect(watcher.next(_live(4, 'four')).show, isNull, reason: 'the same ball again');

    final undo = watcher.next(_live(3, 'four'));
    expect(undo.stop, isTrue, reason: 'an undo takes it off');
    expect(undo.show, isNull);

    final six = watcher.next(_live(4, 'six', id: 'e4b')).show!;
    expect(six.kind, BurstKind.six);
    expect(six.serial, greaterThan(four.serial));

    expect(watcher.next(_live(5, 'ball')).show, isNull, reason: 'a single');
    final out = watcher.next(_live(6, 'wicket')).show!;
    expect(out.kind, BurstKind.wicket);
    expect(out.line, '12 (7)  ·  c Shawn b Chirag');
    expect(out.team, 'BRA', reason: 'OUT belongs to the bowling side');

    // A new ball in the place of an undone one that was never seen.
    expect(watcher.next(_live(6, 'four', id: 'e6b')).show?.kind, BurstKind.four);
    // The second innings starts again from ball 1.
    expect(watcher.next(_live(1, 'six', innings: 2)).show?.kind, BurstKind.six);
    // Another match starts fresh: its last ball is not shown.
    expect(watcher.next(_live(9, 'six', match: 'm2')).show, isNull);
  });

  testWidgets('the graphic plays through and clears itself', (tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var done = 0;
    Widget frame(BurstEvent? event) => MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.green,
        body: EventBurst(event: event, onDone: () => done += 1),
      ),
    );
    for (final kind in BurstKind.values) {
      final event = BurstEvent(kind: kind, serial: kind.index + 1, player: 'Bala', line: '12* (7)', team: 'ALP');
      await tester.pumpWidget(frame(event));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(kind.word), findsWidgets);
      expect(find.text('BALA'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(kind.word), findsNothing, reason: 'gone at the end');
    }
    expect(done, 3);
    await tester.pumpWidget(frame(null));
    expect(tester.takeException(), isNull);
  });
}
