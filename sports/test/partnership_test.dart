import 'package:actiscore/data/models.dart';
import 'package:actiscore/domain/scoring_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const _order = ['a', 'b', 'c', 'd', 'e'];

BallEvent _ball(
  int seq,
  String striker,
  String nonStriker, {
  int runs = 0,
  int extras = 0,
  ExtraType type = ExtraType.none,
  WicketType? wicket,
  String? dismissed,
}) => BallEvent(
  id: 'e$seq',
  inningsId: 'i1',
  seq: seq,
  batterId: striker,
  nonStrikerId: nonStriker,
  bowlerId: 'x',
  runsBat: runs,
  extraRuns: extras,
  extraType: type,
  isWicket: wicket != null,
  wicketType: wicket,
  dismissedPlayerId: dismissed,
);

InningsState _play(List<BallEvent> events, {int overs = 20, int? target}) =>
    const ScoringEngine().compute(
      innings: const Innings(
        id: 'i1',
        matchId: 'm1',
        battingTeamId: 't1',
        bowlingTeamId: 't2',
        number: 1,
      ),
      battingOrder: _order,
      events: events,
      oversLimit: overs,
      target: target,
    );

void main() {
  test('no balls means no partnerships', () {
    expect(_play([]).partnerships.length, 0);
  });

  test('splits runs, balls and extras between the pair', () {
    final s = _play([
      _ball(1, 'a', 'b', runs: 4),
      _ball(2, 'a', 'b', runs: 1),
      _ball(3, 'b', 'a', runs: 6),
      _ball(4, 'b', 'a', extras: 1, type: ExtraType.wide),
      _ball(5, 'b', 'a', runs: 2, extras: 1, type: ExtraType.noBall),
      _ball(6, 'b', 'a', extras: 1, type: ExtraType.legBye),
    ]);
    final stand = s.partnerships.single;
    expect(stand.wicket, 1);
    expect(stand.batterIds.join(','), 'a,b');
    expect(stand.runs, 16);
    expect(stand.balls, 4);
    expect(stand.batterRuns['a'], 5);
    expect(stand.batterRuns['b'], 8);
    expect(stand.batterBalls['a'], 2);
    expect(stand.batterBalls['b'], 3);
    expect(stand.extras, 3);
    expect(stand.isBroken, false);
    // The live stand must agree with the number the overlay already shows.
    expect(stand.runs, s.partnershipRuns);
    expect(stand.balls, s.partnershipBalls);
  });

  test('a wicket closes the stand and the next ball opens a new one', () {
    final s = _play([
      _ball(1, 'a', 'b', runs: 4),
      _ball(2, 'a', 'b', wicket: WicketType.bowled),
      _ball(3, 'c', 'b', runs: 2),
      _ball(4, 'c', 'b', runs: 1, wicket: WicketType.runOut, dismissed: 'b'),
      _ball(5, 'c', 'd', runs: 6),
    ]);
    expect(s.partnerships.map((p) => p.wicket).join(','), '1,2,3');
    expect(s.partnerships.map((p) => p.runs).join(','), '4,3,6');
    expect(s.partnerships.map((p) => p.startScore).join(','), '0,4,7');
    expect(s.partnerships[0].dismissedPlayerId, 'a');
    expect(s.partnerships[1].dismissedPlayerId, 'b');
    expect(s.partnerships[2].isBroken, false);
    expect(s.partnerships.fold<int>(0, (t, p) => t + p.runs), s.runs);
  });

  test('swapping a batter without a wicket starts a fresh stand', () {
    final s = _play([
      _ball(1, 'a', 'b', runs: 4),
      _ball(2, 'c', 'b', runs: 2),
    ]);
    expect(s.partnerships.length, 2);
    expect(s.partnerships.map((p) => p.wicket).join(','), '1,1');
    expect(s.partnerships.fold<int>(0, (t, p) => t + p.runs), s.runs);
  });

  test('old events with no non-striker stay in one stand', () {
    final s = _play([
      _ball(1, 'a', '', runs: 1),
      _ball(2, 'b', '', runs: 1),
      _ball(3, 'a', '', runs: 2),
    ]);
    expect(s.partnerships.single.batterIds.join(','), 'a,b');
    expect(s.partnerships.single.runs, 4);
  });

  test('balls after the innings is over are not counted', () {
    final s = _play([
      _ball(1, 'a', 'b', runs: 6),
      _ball(2, 'a', 'b', runs: 6),
    ], target: 5);
    expect(s.isComplete, true);
    expect(s.partnerships.single.runs, 6);
  });
}
