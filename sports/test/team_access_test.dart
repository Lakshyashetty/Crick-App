import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/models.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/team_access.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/team_members_screen.dart';
import 'package:actiscore/ui/teams_screen.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers like the server, without a network.
class _Server extends ApiClient {
  Map<String, String> roles = {'a': 'captain'};
  String? refuse;
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>?> state() async => {
    'teams': [
      {'id': 'a', 'name': 'Tigers', 'short_name': 'TIG'},
      {'id': 'b', 'name': 'Lions', 'short_name': 'LIO'},
    ],
    'players': [
      {'id': 'a1', 'name': 'Asha', 'team_id': 'a', 'role': 'batter'},
      {'id': 'b1', 'name': 'Bala', 'team_id': 'b', 'role': 'batter'},
    ],
  };

  @override
  Future<Map<String, dynamic>> v1(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path == '/me/teams') {
      return {
        'items': [
          for (final entry in roles.entries)
            {'id': entry.key, 'membershipRole': entry.value},
        ],
      };
    }
    if (method == 'GET') {
      return {
        'items': [
          {'id': 'm1', 'userId': 'u1', 'name': 'Omar', 'role': 'owner', 'state': 'active'},
          {'id': 'm2', 'userId': 'u2', 'name': 'Raj', 'role': 'player', 'state': 'active'},
          {'id': 'm3', 'userId': 'u3', 'name': 'Gone', 'role': 'player', 'state': 'removed'},
        ],
      };
    }
    if (refuse case final message?) throw ApiException(message);
    calls.add('$method $path');
    return {};
  }
}

void main() {
  late _Server server;
  late CricketRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiClient.accessToken = () => 'token';
    TeamAccess.clear();
    server = _Server();
    repo = CricketRepository(client: server);
    await repo.refresh();
  });
  tearDown(() {
    ApiClient.accessToken = () => '';
    TeamAccess.clear();
  });

  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: AppState(repo),
        child: MaterialApp(theme: AppTheme.build(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('only the changed team or player is sent, and a refusal changes nothing', () async {
    const team = Team(id: 'new', name: 'Bears', shortName: 'BEA');
    await repo.upsertTeam(team);
    expect(TeamAccess.isOwner('new'), isTrue);
    await repo.upsertTeam(team.copyWith(name: 'Big Bears'));
    await repo.upsertPlayer(const Player(id: 'n1', name: 'Neel', teamId: 'new'));
    await repo.deletePlayer('a1');
    expect(server.calls, [
      'POST /teams',
      'PATCH /teams/new',
      'POST /teams/new/players',
      'DELETE /teams/a/players/a1',
    ]);
    expect(await repo.getPlayers(teamId: 'a'), isEmpty);

    server.refuse = 'Only the owner, captain or manager can change this team.';
    await expectLater(repo.deletePlayer('b1'), throwsA(isA<ApiException>()));
    await expectLater(repo.deleteTeam('b'), throwsA(isA<ApiException>()));
    expect(await repo.getPlayers(teamId: 'b'), hasLength(1));
    expect((await repo.getTeams()).map((t) => t.id), contains('b'));
  });

  testWidgets('my teams come first with my role', (tester) async {
    await open(tester, const TeamsScreen());
    expect(find.text('My teams'), findsOneWidget);
    expect(find.text('Other teams'), findsOneWidget);
    expect(find.text('Captain'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Tigers')).dy,
      lessThan(tester.getTopLeft(find.text('Lions')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('another team can only be looked at', (tester) async {
    await open(
      tester,
      const TeamDetailScreen(team: Team(id: 'b', name: 'Lions', shortName: 'LIO')),
    );
    expect(find.text('Bala'), findsOneWidget);
    expect(find.textContaining('Only the owner, captain or manager'), findsOneWidget);
    expect(find.text('Add'), findsNothing);
    expect(find.text('Contacts'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.byTooltip('Members'), findsNothing);
  });

  testWidgets('a captain edits the squad but cannot delete the team', (tester) async {
    await open(
      tester,
      const TeamDetailScreen(team: Team(id: 'a', name: 'Tigers', shortName: 'TIG')),
    );
    expect(find.text('Contacts'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Edit team'), findsOneWidget);
    expect(find.text('Leave team'), findsOneWidget);
    expect(find.text('Delete team'), findsNothing);
    await tester.tapAt(const Offset(10, 900));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(server.calls, ['DELETE /teams/a/players/a1']);
    expect(find.text('Empty squad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('members show their role and only staff can change them', (tester) async {
    const team = Team(id: 'a', name: 'Tigers', shortName: 'TIG');
    await TeamAccess.refresh(server);
    await open(tester, const TeamMembersScreen(team: team));
    expect(find.text('Omar'), findsOneWidget);
    expect(find.text('Gone'), findsNothing);
    // The owner has no menu.
    expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make manager'));
    await tester.pumpAndSettle();
    expect(server.calls, ['PATCH /teams/a/members/m2']);

    TeamAccess.update('a', 'player');
    await open(tester, const SizedBox());
    await open(tester, const TeamMembersScreen(team: team));
    expect(find.text('Invite'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
  });
}
