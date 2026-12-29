import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/shared_link.dart';
import 'package:actiscore/data/tournament_api.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:actiscore/ui/tournaments_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends TournamentApi {
  @override
  Future<List<Tournament>> list(String token, {int limit = 30}) async => const [];

  @override
  Future<List<Tournament>> openForEntries() async => [
    Tournament.fromJson(const {
      'id': 'cup1',
      'name': 'City Cup',
      'state': 'published',
      'registrationOpen': true,
    }),
  ];
}

/// The person joins a tournament while the list is behind another page.
class _JoiningApi extends _Api {
  bool joined = false;

  @override
  Future<List<Tournament>> list(String token, {int limit = 30}) async =>
      joined ? openForEntries() : const [];
}

void main() {
  test('the link is found in a full message', () {
    const team = 'https://acti.test/invite/team/abc_DEF-123';
    expect(routeFromSharedText(team), '/invite/team/abc_DEF-123');
    expect(
      routeFromSharedText('Please register.\n\nPlayer 2: $team'),
      '/invite/team/abc_DEF-123',
    );
    expect(routeFromSharedText('http://192.168.1.169:5000/t/cup1'), '/t/cup1');
    expect(routeFromSharedText('https://acti.test/invite/legacy1'), '/invite/legacy1');
    expect(routeFromSharedText('$team and $team'), '/invite/team/abc_DEF-123');
    expect(routeFromSharedText('A: ${team}1 B: ${team}2'), isNull);
    expect(routeFromSharedText('https://example.com/other/1'), isNull);
    expect(routeFromSharedText(''), isNull);
  });

  testWidgets('a captain finds open tournaments and can paste a link', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(CricketRepository());
    await state.load();
    await state.signInWithV1(
      const V1Session(
        accessToken: 'access_1',
        refreshToken: 'refresh_1',
        expiresIn: 900,
        user: V1User(id: 'u1', name: 'Cap', onboardingCompleted: true),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: TournamentsScreen(api: _Api()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open for team entries'), findsOneWidget);
    expect(find.text('City Cup'), findsOneWidget);

    await tester.tap(find.text('Have a link? Open it here'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paste one ActiScore'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'Player 2: https://acti.test/invite/team/token_1234567890',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await tester.pumpAndSettle();
    expect(state.pendingRoute, '/invite/team/token_1234567890');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a joined tournament is listed after coming back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(CricketRepository());
    await state.load();
    await state.signInWithV1(
      const V1Session(
        accessToken: 'access_1',
        refreshToken: 'refresh_1',
        expiresIn: 900,
        user: V1User(id: 'u1', name: 'Raj', onboardingCompleted: true),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _JoiningApi();
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: TournamentsScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your tournaments'), findsNothing);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Invitation'))),
    );
    await tester.pumpAndSettle();
    api.joined = true;
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Your tournaments'), findsOneWidget);
    expect(find.text('Open for team entries'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
