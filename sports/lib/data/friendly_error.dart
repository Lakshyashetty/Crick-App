import 'api_client.dart';
import 'discovery_api.dart';
import 'tournament_api.dart';
import 'v1_api.dart';

/// Text that is safe to show for [error]. Only messages written for people are
/// used; anything else (exceptions, status codes, addresses) becomes [fallback].
String friendlyError(
  Object error, [
  String fallback = 'Something went wrong. Please try again.',
]) => switch (error) {
  ApiException(:final message) => message,
  V1ApiException(:final message) => message,
  TournamentApiException(:final message) => message,
  DiscoveryApiException(:final message) => message,
  _ => fallback,
};
