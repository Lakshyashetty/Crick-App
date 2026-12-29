import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'fixture.dart';
import 'server_message.dart';

class TournamentGroup {
  const TournamentGroup({
    required this.round,
    required this.name,
    required this.teams,
  });

  final String round;
  final String name;
  final List<String> teams;

  factory TournamentGroup.fromJson(Map<String, dynamic> json) =>
      TournamentGroup(
        round: json['round']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        teams: (json['teams'] as List?)?.map((e) => '$e').toList() ?? const [],
      );

  Map<String, dynamic> toJson() => {
    'round': round,
    'name': name,
    'teams': teams,
  };
}

class Tournament {
  const Tournament({
    required this.id,
    required this.name,
    required this.city,
    required this.ground,
    required this.organiserName,
    required this.organiserNumber,
    required this.organiserEmail,
    required this.startDate,
    required this.endDate,
    required this.category,
    required this.ballType,
    required this.pitchType,
    required this.matchTypes,
    required this.bannerUrl,
    required this.logoUrl,
    required this.teamTarget,
    required this.needsOfficials,
    required this.rounds,
    required this.groups,
    required this.heroes,
    required this.sponsors,
    required this.createdAt,
    required this.matchCount,
    this.state = 'published',
    this.registrationState = 'closed',
    this.registrationOpen = false,
    this.capacity = 0,
    this.approvedCount = 0,
    this.slotsLeft,
    this.rulesVersion = 1,
    this.squadLockAt,
    this.registrationClosesAt,
    this.membershipRole = '',
  });

  final String id;
  final String name;
  final String city;
  final String ground;
  final String organiserName;
  final String organiserNumber;
  final String organiserEmail;
  final DateTime? startDate;
  final DateTime? endDate;
  final String category;
  final String ballType;
  final String pitchType;
  final List<String> matchTypes;
  final String bannerUrl;
  final String logoUrl;
  final int teamTarget;
  final bool needsOfficials;
  final List<String> rounds;
  final List<TournamentGroup> groups;
  final Map<String, dynamic> heroes;
  final List<dynamic> sponsors;
  final DateTime? createdAt;
  final int matchCount;
  final String state;
  final String registrationState;
  final bool registrationOpen;
  final int capacity;
  final int approvedCount;
  final int? slotsLeft;
  final int rulesVersion;
  final DateTime? squadLockAt;

  /// Last moment for team entries, null when the organiser set none.
  final DateTime? registrationClosesAt;
  final String membershipRole;

  bool get isDraft => state == 'draft';
  bool get isPublished => state == 'published';
  bool get isInProgress => state == 'in_progress';
  bool get isCompleted => state == 'completed';
  bool get isCancelled => state == 'cancelled';
  bool get isOwner => membershipRole == 'owner';
  bool get canPublish => isDraft;
  bool get canOpenRegistration =>
      (isPublished || isInProgress) && !registrationOpen;
  bool get canCloseRegistration => registrationOpen;

  factory Tournament.fromJson(Map<String, dynamic> json) => Tournament(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? 'Tournament',
    city: json['city']?.toString() ?? '',
    ground: json['ground']?.toString() ?? '',
    organiserName: json['organiserName']?.toString() ?? '',
    organiserNumber: json['organiserNumber']?.toString() ?? '',
    organiserEmail: json['organiserEmail']?.toString() ?? '',
    startDate: _date(json['startDate']),
    endDate: _date(json['endDate']),
    category: json['category']?.toString() ?? 'OPEN',
    ballType: json['ballType']?.toString() ?? 'Tennis',
    pitchType: json['pitchType']?.toString() ?? 'Turf',
    matchTypes: (json['matchTypes'] as List?)?.map((e) => '$e').toList() ?? const [],
    bannerUrl: json['bannerUrl']?.toString() ?? '',
    logoUrl: json['logoUrl']?.toString() ?? '',
    teamTarget: (json['teamTarget'] as num?)?.toInt() ?? 0,
    needsOfficials: json['needsOfficials'] == true,
    rounds: (json['rounds'] as List?)?.map((e) => '$e').toList() ?? const [],
    groups:
        (json['groups'] as List?)
            ?.whereType<Map>()
            .map((e) => TournamentGroup.fromJson(e.cast<String, dynamic>()))
            .toList() ??
        const [],
    heroes: (json['heroes'] as Map?)?.cast<String, dynamic>() ?? const {},
    sponsors: (json['sponsors'] as List?) ?? const [],
    createdAt: _date(json['createdAt']),
    matchCount: (json['matchCount'] as num?)?.toInt() ?? 0,
    state: json['state']?.toString() ?? 'published',
    registrationState: json['registrationState']?.toString() ?? 'closed',
    registrationOpen: json['registrationOpen'] == true,
    capacity: (json['capacity'] as num?)?.toInt() ?? 0,
    approvedCount: (json['approvedCount'] as num?)?.toInt() ?? 0,
    slotsLeft: (json['slotsLeft'] as num?)?.toInt(),
    rulesVersion: (json['rulesVersion'] as num?)?.toInt() ?? 1,
    squadLockAt: _date(json['squadLockAt']),
    registrationClosesAt: _date(json['registrationClosesAt']),
    membershipRole: json['membershipRole']?.toString() ?? '',
  );

  static DateTime? _date(Object? value) {
    final millis = (value as num?)?.toInt();
    if (millis == null || millis <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(millis);
  }

  String get dateRange {
    if (startDate == null && endDate == null) return 'Dates to be announced';
    String one(DateTime date) =>
        '${date.day.toString().padLeft(2, '0')} ${_months[date.month - 1]} ${date.year}';
    if (startDate != null && endDate != null) {
      return '${one(startDate!)} to ${one(endDate!)}';
    }
    return one(startDate ?? endDate!);
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
}

class TournamentApiException implements Exception {
  const TournamentApiException(this.message, [this.statusCode, this.code]);

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

/// Client for `/api/v1` tournament management + collaboration endpoints.
class TournamentApi {
  TournamentApi({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;
  String? _baseCache;

  Future<String> _base() async {
    final cached = _baseCache;
    if (cached != null) return cached;
    final base = await _client.baseUrl();
    if (base == null) {
      throw const TournamentApiException('Cannot reach the ActiScore server.');
    }
    _baseCache = base;
    return base;
  }

  Future<Map<String, dynamic>> _json(
    String path,
    String? token, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final base = await _base();
    final uri = Uri.parse('$base/api/v1$path');
    final headers = {
      'Authorization': 'Bearer ${token ?? ''}',
      'Content-Type': 'application/json',
    };
    late http.Response res;
    try {
      res = switch (method) {
        'POST' =>
          await http
              .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
              .timeout(const Duration(seconds: 25)),
        'PATCH' =>
          await http
              .patch(uri, headers: headers, body: jsonEncode(body ?? const {}))
              .timeout(const Duration(seconds: 25)),
        'DELETE' =>
          await http
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 25)),
        _ =>
          await http
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 25)),
      };
    } catch (_) {
      throw const TournamentApiException('Cannot reach the ActiScore server.');
    }
    Map<String, dynamic> data = const {};
    if (res.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {
        // non-JSON error body
      }
    }
    if (res.statusCode >= 400) {
      final error = data['error'];
      if (error is Map) {
        throw TournamentApiException(
          serverMessage(res.statusCode, error),
          res.statusCode,
          error['code']?.toString(),
        );
      }
      throw TournamentApiException(
        serverMessage(res.statusCode, error),
        res.statusCode,
      );
    }
    return data;
  }

  static List<Map<String, dynamic>> _list(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  /* ------------------------------------------------------------ tours */

  Future<List<Tournament>> list(String token, {int limit = 30}) async {
    final data = await _json('/me/tournaments?limit=$limit', token);
    return _list(data['items']).map(Tournament.fromJson).toList();
  }

  /// Every published tournament that is taking team entries right now.
  Future<List<Tournament>> openForEntries() async {
    final data = await _json('/tournaments?limit=50', null);
    return _list(data['items'])
        .map(Tournament.fromJson)
        .where((tournament) => tournament.registrationOpen)
        .toList();
  }

  Future<Tournament> create(String token, Map<String, dynamic> payload) async {
    final data = await _json('/tournaments', token, method: 'POST', body: payload);
    return Tournament.fromJson(Map<String, dynamic>.from(data['tournament'] as Map));
  }

  Future<Tournament> get(String token, String id) async {
    final data = await _json('/tournaments/${Uri.encodeComponent(id)}', token);
    return Tournament.fromJson(Map<String, dynamic>.from(data['tournament'] as Map));
  }

  Future<Tournament> update(
    String token,
    String id,
    Map<String, dynamic> payload,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}',
      token,
      method: 'PATCH',
      body: payload,
    );
    return Tournament.fromJson(Map<String, dynamic>.from(data['tournament'] as Map));
  }

  Future<void> delete(String token, String id) async {
    await _json('/tournaments/${Uri.encodeComponent(id)}', token, method: 'DELETE');
  }

  Future<Tournament> publish(String token, String id) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/publish',
      token,
      method: 'POST',
    );
    return Tournament.fromJson(Map<String, dynamic>.from(data['tournament'] as Map));
  }

  Future<Tournament> openRegistration(String token, String id) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/registration/open',
      token,
      method: 'POST',
    );
    return Tournament.fromJson(Map<String, dynamic>.from(data['tournament'] as Map));
  }

  Future<Tournament> closeRegistration(String token, String id) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/registration/close',
      token,
      method: 'POST',
    );
    return Tournament.fromJson(Map<String, dynamic>.from(data['tournament'] as Map));
  }

  /* ---------------------------------------------------- access / members */

  Future<Map<String, dynamic>> access({String? token, required String id}) async {
    final data = await _json('/tournaments/${Uri.encodeComponent(id)}/access', token);
    return Map<String, dynamic>.from(data['access'] as Map? ?? const {});
  }

  Future<({List<Map<String, dynamic>> items, List<String> permissionKeys})> members(
    String token,
    String id,
  ) async {
    final data = await _json('/tournaments/${Uri.encodeComponent(id)}/members', token);
    return (
      items: _list(data['items']),
      permissionKeys: (data['permissionKeys'] as List?)?.map((e) => '$e').toList() ?? const [],
    );
  }

  Future<List<Map<String, dynamic>>> invitations(String token, String id) async {
    final data = await _json('/tournaments/${Uri.encodeComponent(id)}/invitations', token);
    return _list(data['items']);
  }

  Future<Map<String, dynamic>> invite(
    String token,
    String id,
    Map<String, dynamic> payload,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/invitations',
      token,
      method: 'POST',
      body: payload,
    );
    return Map<String, dynamic>.from(data['invitation'] as Map? ?? const {});
  }

  Future<void> revokeInvitation(String token, String id, String invitationId) async {
    await _json(
      '/tournaments/${Uri.encodeComponent(id)}/invitations/${Uri.encodeComponent(invitationId)}',
      token,
      method: 'DELETE',
    );
  }

  Future<Map<String, dynamic>> acceptInvitation(String token, String inviteToken) async {
    final data = await _json(
      '/tournament-invitations/${Uri.encodeComponent(inviteToken)}/accept',
      token,
      method: 'POST',
    );
    return data;
  }

  Future<Map<String, dynamic>> acceptTeamInvitation(String token, String inviteToken) async {
    final data = await _json(
      '/invitations/${Uri.encodeComponent(inviteToken)}/accept',
      token,
      method: 'POST',
    );
    return data;
  }

  /// Legacy `/invite/<token>` fallback: backend checks team then tournament.
  Future<Map<String, dynamic>> acceptInvitationLink(String token, String inviteToken) async {
    final data = await _json(
      '/invitation-links/${Uri.encodeComponent(inviteToken)}/accept',
      token,
      method: 'POST',
    );
    return data;
  }

  Future<Map<String, dynamic>> updateMember(
    String token,
    String id,
    String memberId,
    Map<String, dynamic> payload,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/members/${Uri.encodeComponent(memberId)}',
      token,
      method: 'PATCH',
      body: payload,
    );
    return Map<String, dynamic>.from(data['member'] as Map? ?? const {});
  }

  Future<void> removeMember(String token, String id, String memberId) async {
    await _json(
      '/tournaments/${Uri.encodeComponent(id)}/members/${Uri.encodeComponent(memberId)}',
      token,
      method: 'DELETE',
    );
  }

  /* -------------------------------------------------------- registrations */

  Future<List<Map<String, dynamic>>> registrations(String token, String id) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/registrations',
      token,
    );
    return _list(data['items']);
  }

  Future<List<Map<String, dynamic>>> myRegistrations(String token, String id) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/my-registrations',
      token,
    );
    return _list(data['items']);
  }

  /// The signed-in user's team entries together with the last date for entries.
  Future<({List<Map<String, dynamic>> items, DateTime? closesAt})> myEntries(
    String token,
    String id,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/my-registrations',
      token,
    );
    final closesAt = (data['registrationClosesAt'] as num?)?.toInt();
    return (
      items: _list(data['items']),
      closesAt: closesAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(closesAt),
    );
  }

  /// Personal registration links for squad players without an account. All
  /// missing players when [playerIds] is null.
  Future<
    ({List<Map<String, dynamic>> items, String teamName, String tournamentName})
  >
  playerLinks(
    String token,
    String id,
    String registrationId, {
    List<String>? playerIds,
  }) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/registrations/${Uri.encodeComponent(registrationId)}/player-links',
      token,
      method: 'POST',
      body: {if (playerIds != null) 'playerIds': playerIds},
    );
    return (
      items: _list(data['items']),
      teamName: data['teamName']?.toString() ?? 'the team',
      tournamentName: data['tournamentName']?.toString() ?? 'the tournament',
    );
  }

  /// Links the captain's own account to their name in the squad.
  Future<void> claimPlayer(
    String token,
    String id,
    String registrationId,
    String playerId,
  ) async {
    await _json(
      '/tournaments/${Uri.encodeComponent(id)}/registrations/${Uri.encodeComponent(registrationId)}/players/${Uri.encodeComponent(playerId)}/claim',
      token,
      method: 'POST',
    );
  }

  Future<Map<String, dynamic>> reviewRegistration(
    String token,
    String id,
    String registrationId, {
    String? status,
    String? feeStatus,
    String? note,
  }) async {
    final body = <String, dynamic>{
      if (status != null) 'status': status,
      if (feeStatus != null) 'feeStatus': feeStatus,
      if (note != null) 'note': note,
    };
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/registrations/${Uri.encodeComponent(registrationId)}',
      token,
      method: 'PATCH',
      body: body,
    );
    return Map<String, dynamic>.from(data['registration'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updateSquad(
    String token,
    String id,
    String registrationId,
    List<String> playerIds,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/registrations/${Uri.encodeComponent(registrationId)}/squad',
      token,
      method: 'POST',
      body: {'playerIds': playerIds},
    );
    return Map<String, dynamic>.from(data['registration'] as Map? ?? const {});
  }

  Future<List<Map<String, dynamic>>> approvedTeams(String id) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/teams',
      null,
    );
    return _list(data['items']);
  }

  /* ------------------------------------------------------------ fixtures */

  static String _fixturePath(String id, [String tail = '']) =>
      '/tournaments/${Uri.encodeComponent(id)}/fixtures$tail';

  Future<FixtureList> fixtures(String id) async {
    final data = await _json(_fixturePath(id), null);
    return FixtureList(
      items: _list(data['items']).map(Fixture.fromJson).toList(),
      stages: _list(data['stages']).map(FixtureStage.fromJson).toList(),
    );
  }

  /// The draw as it would look, without saving. [clash] is true when it does
  /// not fit next to the matches that are already in the schedule.
  Future<({List<Fixture> items, bool clash})> previewFixtures(
    String token,
    String id,
    Map<String, dynamic> body,
  ) async {
    final data = await _json(_fixturePath(id, '/preview'), token, method: 'POST', body: body);
    return (
      items: _list(data['fixtures']).map(Fixture.fromJson).toList(),
      clash: _list(data['conflicts']).isNotEmpty,
    );
  }

  Future<void> publishFixtures(String token, String id, Map<String, dynamic> body) =>
      _json(_fixturePath(id, '/publish'), token, method: 'POST', body: body);

  Future<void> updateFixture(
    String token,
    String id,
    String fixtureId, {
    required DateTime? scheduledAt,
    required String venue,
  }) => _json(
    _fixturePath(id, '/${Uri.encodeComponent(fixtureId)}'),
    token,
    method: 'PATCH',
    body: {
      'scheduledAt': scheduledAt?.millisecondsSinceEpoch,
      'venue': venue,
      'status': scheduledAt == null ? 'draft' : 'scheduled',
    },
  );

  /// [status] is completed, abandoned or cancelled.
  Future<void> setFixtureResult(
    String token,
    String id,
    String fixtureId, {
    required String status,
    String winnerTeamId = '',
  }) => _json(
    _fixturePath(id, '/${Uri.encodeComponent(fixtureId)}/result'),
    token,
    method: 'POST',
    body: {
      'status': status,
      if (winnerTeamId.isNotEmpty) 'winnerTeamId': winnerTeamId,
    },
  );

  /// Match id to score this fixture with. Asking again returns the same id.
  Future<String> fixtureMatchId(
    String token,
    String id,
    String fixtureId, {
    required int overs,
  }) async {
    final data = await _json(
      _fixturePath(id, '/${Uri.encodeComponent(fixtureId)}/match'),
      token,
      method: 'POST',
      body: {'overs': overs},
    );
    final match = data['match'];
    final matchId = match is Map ? match['matchId']?.toString() ?? '' : '';
    if (matchId.isEmpty) {
      throw const TournamentApiException('Could not start this match. Please try again.');
    }
    return matchId;
  }

  /// A match started from "Start a match" inside this tournament. The server
  /// gives it its own fixture, so its result counts in the points table.
  Future<String> tournamentMatchId(
    String token,
    String id, {
    required String teamAId,
    required String teamBId,
    required int overs,
    String venue = '',
  }) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/matches',
      token,
      method: 'POST',
      body: {
        'teamAId': teamAId,
        'teamBId': teamBId,
        'overs': overs,
        if (venue.trim().isNotEmpty) 'venue': venue.trim(),
      },
    );
    final match = data['match'];
    final matchId = match is Map ? match['matchId']?.toString() ?? '' : '';
    if (matchId.isEmpty) {
      throw const TournamentApiException('Could not start this match. Please try again.');
    }
    return matchId;
  }

  /// Number of captains who got the reminder.
  Future<int> remindFixture(String token, String id, String fixtureId) async {
    final data = await _json(
      _fixturePath(id, '/${Uri.encodeComponent(fixtureId)}/remind'),
      token,
      method: 'POST',
    );
    return (data['notified'] as num?)?.toInt() ?? 0;
  }

  Future<void> deleteFixtureStage(String token, String id, String stageId) => _json(
    '/tournaments/${Uri.encodeComponent(id)}/stages/${Uri.encodeComponent(stageId)}',
    token,
    method: 'DELETE',
  );

  Future<List<Map<String, dynamic>>> standings(String id) async {
    final data = await _json('/tournaments/${Uri.encodeComponent(id)}/standings', null);
    return _list(data['rows']);
  }

  /* -------------------------------------------------------- announcements */

  Future<List<Map<String, dynamic>>> announcements({
    String? token,
    required String id,
  }) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/announcements',
      token,
    );
    return _list(data['items']);
  }

  Future<Map<String, dynamic>> createAnnouncement(
    String token,
    String id,
    Map<String, dynamic> payload,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/announcements',
      token,
      method: 'POST',
      body: payload,
    );
    return Map<String, dynamic>.from(data['announcement'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> updateAnnouncement(
    String token,
    String id,
    String announcementId,
    Map<String, dynamic> payload,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/announcements/${Uri.encodeComponent(announcementId)}',
      token,
      method: 'PATCH',
      body: payload,
    );
    return Map<String, dynamic>.from(data['announcement'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> approveAnnouncement(
    String token,
    String id,
    String announcementId,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/announcements/${Uri.encodeComponent(announcementId)}/approve',
      token,
      method: 'POST',
    );
    return Map<String, dynamic>.from(data['announcement'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> rejectAnnouncement(
    String token,
    String id,
    String announcementId,
    String reason,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/announcements/${Uri.encodeComponent(announcementId)}/reject',
      token,
      method: 'POST',
      body: {'reason': reason},
    );
    return Map<String, dynamic>.from(data['announcement'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> publishAnnouncement(
    String token,
    String id,
    String announcementId,
  ) async {
    final data = await _json(
      '/tournaments/${Uri.encodeComponent(id)}/announcements/${Uri.encodeComponent(announcementId)}/publish',
      token,
      method: 'POST',
    );
    return Map<String, dynamic>.from(data['announcement'] as Map? ?? const {});
  }

  Future<void> deleteAnnouncement(
    String token,
    String id,
    String announcementId,
  ) async {
    await _json(
      '/tournaments/${Uri.encodeComponent(id)}/announcements/${Uri.encodeComponent(announcementId)}',
      token,
      method: 'DELETE',
    );
  }
}
