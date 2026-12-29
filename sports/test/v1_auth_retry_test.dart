import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/data/v1_auth_retry.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RefreshApi extends V1Api {
  int refreshCalls = 0;

  @override
  Future<V1Session> refresh({required String refreshToken}) async {
    refreshCalls += 1;
    return V1Session(
      accessToken: 'access_new',
      refreshToken: 'refresh_new',
      expiresIn: 900,
      user: const V1User(id: 'u1', name: 'Asha', onboardingCompleted: true),
    );
  }
}

void main() {
  test('expired V1 access token is refreshed and request retried once', () async {
    SharedPreferences.setMockInitialValues({});
    final api = _RefreshApi();
    final state = AppState(CricketRepository(), api: api);
    await state.load();
    await state.signInWithV1(
      const V1Session(
        accessToken: 'access_old',
        refreshToken: 'refresh_old',
        expiresIn: 900,
        user: V1User(id: 'u1', name: 'Asha', onboardingCompleted: true),
      ),
    );
    final seen = <String>[];
    final result = await withV1AuthRetry<String>(state, (token) async {
      seen.add(token);
      if (token == 'access_old') {
        throw const V1ApiException(
          'Invalid or expired access token',
          code: 'UNAUTHENTICATED',
          status: 401,
        );
      }
      return 'ok:$token';
    });
    expect(result, 'ok:access_new');
    expect(seen, ['access_old', 'access_new']);
    expect(api.refreshCalls, 1);
    expect(state.accessToken, 'access_new');
  });
}
