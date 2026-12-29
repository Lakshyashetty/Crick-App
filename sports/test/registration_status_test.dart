import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/public_tournament_screen.dart';
import 'package:actiscore/ui/registration_status_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _player(int i, {bool registered = false}) => {
  'playerId': 'p$i',
  'name': 'Player $i',
  'role': 'batter',
  'registered': registered,
  'username': registered ? 'player_$i' : '',
  'userId': registered ? 'u$i' : null,
};

Map<String, dynamic> _entry(
  List<Map<String, dynamic>> roster, {
  String status = 'waitlisted',
  String reason = 'players',
  bool canManage = true,
}) => {
  'id': 'reg_1',
  'teamId': 't1',
  'team': {'id': 't1', 'name': 'Tigers', 'shortName': 'TIG'},
  'status': status,
  'waitReason': reason,
  'feeStatus': 'unpaid',
  'playersRequired': true,
  'canManage': canManage,
  'roster': roster,
};

class _FakeApi extends TournamentApi {
  _FakeApi(this.entry);

  Map<String, dynamic> entry;
  final List<List<String>?> linkCalls = [];
  final List<String> claimed = [];
  final List<List<String>> squads = [];
  Object? squadError;

  @override
  Future<({List<Map<String, dynamic>> items, DateTime? closesAt})> myEntries(
    String token,
    String id,
  ) async => (items: [entry], closesAt: DateTime(2026, 12, 28, 23, 59));

  @override
  Future<
    ({List<Map<String, dynamic>> items, String teamName, String tournamentName})
  >
  playerLinks(
    String token,
    String id,
    String registrationId, {
    List<String>? playerIds,
  }) async {
    linkCalls.add(playerIds);
    return (
      items: [
        for (final p in pendingPlayers(entry))
          if (playerIds == null || playerIds.contains(p['playerId']))
            {
              'playerId': p['playerId'],
              'name': p['name'],
              'inviteUrl': 'https://acti.test/invite/team/${p['playerId']}',
            },
      ],
      teamName: 'Tigers',
      tournamentName: 'City Cup',
    );
  }

  @override
  Future<void> claimPlayer(
    String token,
    String id,
    String registrationId,
    String playerId,
  ) async => claimed.add(playerId);

  @override
  Future<Map<String, dynamic>> updateSquad(
    String token,
    String id,
    String registrationId,
    List<String> playerIds,
  ) async {
    final error = squadError;
    if (error != null) throw error;
    squads.add(playerIds);
    return entry;
  }
}

class _WaitingV1Api extends V1Api {
  @override
  Future<List<Map<String, dynamic>>> fetchMyEntries(
    String accessToken,
    String tournamentId,
  ) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchFixtures(String tournamentId) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchStandings(String tournamentId) async => const [];

  @override
  Future<Map<String, dynamic>> fetchTournamentRules(String tournamentId) async => const {};

  @override
  Future<List<Map<String, dynamic>>> fetchPublicTournamentAnnouncements(
    String tournamentId,
  ) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchPublicTournamentTeams(
    String tournamentId,
  ) async => const [];

  @override
  Future<Map<String, dynamic>> fetchPublicTournament(String id) async => {
    'id': id,
    'name': 'City Cup',
    'state': 'published',
    'registrationOpen': true,
    'registrationClosesAt': 1800000000000,
  };

  @override
  Future<List<Map<String, dynamic>>> listMyTeams(String accessToken) async => [
    {'id': 't1', 'name': 'Tigers', 'shortName': 'TIG'},
  ];

  @override
  Future<Map<String, dynamic>> fetchTeam(String teamId) async => {
    'id': teamId,
    'players': [
      {'id': 'p1', 'name': 'Player 1', 'role': 'batter'},
      {'id': 'p2', 'name': 'Player 2', 'role': 'batter'},
    ],
  };

  @override
  Future<Map<String, dynamic>> submitTournamentRegistration({
    required String accessToken,
    required String tournamentId,
    required String teamId,
    required List<String> playerIds,
  }) async => _entry([_player(1), _player(2)]);
}

Future<AppState> _signedIn() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(CricketRepository());
  await state.load();
  await state.signInWithV1(
    const V1Session(
      accessToken: 'access_1',
      refreshToken: 'refresh_1',
      expiresIn: 900,
      user: V1User(
        id: 'u_cap',
        name: 'Cap',
        phoneE164: '+919876543210',
        onboardingCompleted: true,
      ),
    ),
  );
  return state;
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(360, 720),
}) async {
  final state = await _signedIn();
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.build(), home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late List<String> copied;

  setUp(() {
    copied = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });

  testWidgets('captain sees who is missing and copies every link', (tester) async {
    final api = _FakeApi(
      _entry([_player(1, registered: true), _player(2), _player(3)]),
    );
    await _pump(tester, RegistrationStatusScreen(tournamentId: 'c1', api: api));

    expect(find.text('WAITING LIST'), findsOneWidget);
    expect(find.text('1 of 3 players registered'), findsOneWidget);
    expect(find.text('@player_1'), findsOneWidget);
    expect(find.text('Not registered yet'), findsNWidgets(2));
    expect(find.textContaining('28 Dec 2026, 11:59 PM'), findsOneWidget);

    await tester.tap(find.text('Copy links for 2 players'));
    await tester.pumpAndSettle();
    expect(copied.single, contains('Player 2: https://acti.test/invite/team/p2'));
    expect(copied.single, contains('Player 3: https://acti.test/invite/team/p3'));
    expect(copied.single, contains('Tigers in City Cup'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('captain can say "this is me" and remove a player', (tester) async {
    final api = _FakeApi(_entry([_player(1), _player(2), _player(3)]));
    await _pump(tester, RegistrationStatusScreen(tournamentId: 'c1', api: api));

    await tester.ensureVisible(find.byTooltip('Player options').first);
    await tester.tap(find.byTooltip('Player options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('This is me'));
    await tester.pumpAndSettle();
    expect(api.claimed, ['p1']);

    await tester.ensureVisible(find.byTooltip('Player options').at(1));
    await tester.tap(find.byTooltip('Player options').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from squad'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(api.squads, [
      ['p1', 'p3'],
    ]);
  });

  testWidgets('unexpected errors are never shown as they are', (tester) async {
    final api = _FakeApi(_entry([_player(1), _player(2)]))
      ..squadError = StateError('socket 0x1F closed');
    await _pump(tester, RegistrationStatusScreen(tournamentId: 'c1', api: api));
    await tester.ensureVisible(find.byTooltip('Player options').first);
    await tester.tap(find.byTooltip('Player options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from squad'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Could not update the squad.'), findsOneWidget);
    expect(find.textContaining('socket'), findsNothing);
  });

  testWidgets('a player only reads the entry', (tester) async {
    final api = _FakeApi(_entry([_player(1), _player(2)], canManage: false));
    await _pump(tester, RegistrationStatusScreen(tournamentId: 'c1', api: api));
    expect(find.text('0 of 2 players registered'), findsOneWidget);
    expect(find.byTooltip('Player options'), findsNothing);
    expect(find.text('Add player'), findsNothing);
  });

  testWidgets('after submitting, the captain is told to send the links', (tester) async {
    await _pump(
      tester,
      PublicTournamentScreen(tournamentId: 'c1', v1Api: _WaitingV1Api()),
      // Tall enough to build the whole list, including the form at its end.
      size: const Size(420, 1800),
    );
    final submit = find.widgetWithText(FilledButton, 'Submit registration');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('Your team is on the waiting list'), findsOneWidget);
    expect(find.text('Send links to players'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('status texts match the reason', () {
    String text(String status, String reason) =>
        registrationMessage(_entry(const [], status: status, reason: reason));
    expect(text('waitlisted', 'full'), contains('tournament is full'));
    expect(text('rejected', 'deadline'), contains('Entries closed'));
    expect(text('submitted', ''), contains('with the organiser'));
    expect(formatLastDate(DateTime(2026, 1, 5, 0, 5)), '5 Jan 2026, 12:05 AM');
  });
}
