import 'package:actiscore/data/friendly_error.dart';
import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/server_message.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/edit_profile_sheet.dart';
import 'package:actiscore/ui/friendly_error_view.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = V1User(
  id: 'u1',
  name: 'Para',
  username: 'para_1234',
  email: 'para@example.com',
  phoneE164: '+919999900001',
  onboardingCompleted: true,
);

class _Api extends V1Api {
  _Api();

  final V1User refreshed = const V1User(id: '');
  int refreshCalls = 0;
  V1ApiException? refreshError;
  V1ApiException? saveError;

  @override
  Future<V1Session> refresh({required String refreshToken}) async {
    refreshCalls += 1;
    if (refreshError case final error?) throw error;
    return V1Session(
      accessToken: 'access_new',
      refreshToken: 'refresh_new',
      expiresIn: 900,
      user: refreshed,
    );
  }

  @override
  Future<V1User> fetchMe(String accessToken) async => _user;

  @override
  Future<UsernameCheck> checkUsername(
    String username, {
    String name = '',
    String? accessToken,
  }) async => const UsernameCheck(available: true);

  @override
  Future<V1User> updateMe({
    required String accessToken,
    required String name,
    required String username,
    required String email,
  }) async {
    if (saveError != null) throw saveError!;
    return V1User(
      id: 'u1',
      name: name,
      username: username,
      email: email,
      phoneE164: '+919999900001',
      onboardingCompleted: true,
    );
  }
}

Future<AppState> _signedIn(_Api api) async {
  final state = AppState(CricketRepository(), api: api);
  await state.load();
  await state.signInWithV1(
    const V1Session(
      accessToken: 'access_old',
      refreshToken: 'refresh_old',
      expiresIn: 900,
      user: _user,
    ),
  );
  return state;
}

Future<void> _openSheet(WidgetTester tester, AppState state, _Api api) async {
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => EditProfileSheet(state: state, v1Api: api),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('renewing the session keeps the player signed in as themselves', () async {
    final api = _Api();
    final state = await _signedIn(api);
    final results = await Future.wait([
      state.refreshV1Session(),
      state.refreshV1Session(),
    ]);
    expect(results, [true, true]);
    expect(api.refreshCalls, 1);
    expect(state.userName, 'Para');
    expect(state.userId, 'u1');
    expect(state.email, 'para@example.com');
    expect(state.accessToken, 'access_new');
  });

  test('only the server ends a session, a bad connection does not', () async {
    final api = _Api();
    final state = await _signedIn(api);
    api.refreshError = const V1ApiException('Busy', status: 503);
    await expectLater(
      state.renewAccessToken('access_old'),
      throwsA(isA<ApiException>()),
    );
    api.refreshError = const V1ApiException('Over', status: 401);
    expect(await state.renewAccessToken('access_old'), isNull);
    api.refreshError = null;
    expect(await state.renewAccessToken('access_old'), 'access_new');
  });

  test('an account already lost by the old bug comes back', () async {
    SharedPreferences.setMockInitialValues({
      'v1_access_token': 'access_old',
      'v1_refresh_token': 'refresh_old',
      'v1_session_user': '{"id":"","name":""}',
      'auth_role': 'scorer',
      'auth_id': '',
      'auth_name': 'Player',
      'auth_email': '',
      'auth_token': 'access_old',
    });
    final state = AppState(CricketRepository(), api: _Api());
    await state.load();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.userName, 'Para');
    expect(state.userId, 'u1');
    expect(state.needsOnboarding, isFalse);
  });

  testWidgets('saving the profile closes the sheet without an error', (tester) async {
    final api = _Api();
    final state = await _signedIn(api);
    await _openSheet(tester, state, api);
    expect(find.text('para@example.com'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Laksh');
    await tester.enterText(find.byKey(const Key('username-field')), 'laksh_king');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    // Walk through the closing animation, where the old sheet crashed.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Your Cricket Profile'), findsNothing);
    expect(state.userName, 'Laksh');
    expect(state.v1User?.username, 'laksh_king');
  });

  testWidgets('cancelling is clean and a taken username stays on the sheet', (tester) async {
    final api = _Api()
      ..saveError = const V1ApiException(
        'This username is already taken. Please choose a different one.',
        code: 'USERNAME_TAKEN',
        status: 409,
      );
    final state = await _signedIn(api);
    await _openSheet(tester, state, api);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('This username is already taken. Please choose a different one.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Your Cricket Profile'), findsNothing);
    expect(state.userName, 'Para');
  });

  testWidgets('a broken screen shows a calm message in any space', (tester) async {
    for (final size in const [Size(400, 700), Size(80, 30)]) {
      await tester.pumpWidget(
        Center(
          child: SizedBox.fromSize(size: size, child: const FriendlyErrorView()),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Something went wrong'), findsOneWidget);
    }
  });

  test('technical errors never reach the user', () {
    expect(
      friendlyError(StateError('Null check operator used on a null value')),
      'Something went wrong. Please try again.',
    );
    expect(friendlyError(const V1ApiException('Enter a valid phone number')), 'Enter a valid phone number');
    expect(serverMessage(500, 'internal error'), 'Something went wrong on our side. Please try again.');
    expect(serverMessage(404, null), 'Something went wrong. Please try again.');
    expect(serverMessage(409, {'message': 'player already linked'}), 'Player already linked');
  });
}
