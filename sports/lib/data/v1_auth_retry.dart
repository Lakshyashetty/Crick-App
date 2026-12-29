import '../state/app_state.dart';
import 'tournament_api.dart';
import 'v1_api.dart';

/// Runs an authenticated V1 call and retries once after rotating the refresh
/// token when the short-lived access token has expired (401/UNAUTHENTICATED).
Future<T> withV1AuthRetry<T>(
  AppState state,
  Future<T> Function(String token) action,
) async {
  String currentToken() => state.accessToken.isNotEmpty
      ? state.accessToken
      : (state.session?.token ?? '');

  var token = currentToken();
  try {
    return await action(token);
  } catch (error) {
    final isUnauthorized = switch (error) {
      V1ApiException(:final status, :final code) =>
        status == 401 || code == 'UNAUTHENTICATED',
      TournamentApiException(:final statusCode, :final code) =>
        statusCode == 401 || code == 'UNAUTHENTICATED',
      _ => false,
    };
    if (!isUnauthorized) rethrow;
    final refreshed = await state.refreshV1Session();
    if (!refreshed) rethrow;
    token = currentToken();
    return await action(token);
  }
}
