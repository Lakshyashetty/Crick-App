import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// Which teams the signed-in person belongs to, and as what. The server checks
/// every change again; this only decides what the screens offer.
abstract final class TeamAccess {
  static const _staff = {'owner', 'captain', 'manager'};
  static int _account = 0;

  /// Team id to role (owner, captain, manager or player); null until the
  /// server has answered.
  static final ValueNotifier<Map<String, String>?> roles = ValueNotifier(null);

  static String? roleOf(String teamId) => roles.value?[teamId];
  static bool isMember(String teamId) => roleOf(teamId) != null;
  static bool isOwner(String teamId) => roleOf(teamId) == 'owner';

  /// Edit the team, its players and its members.
  static bool canEdit(String teamId) => _staff.contains(roleOf(teamId));

  static Future<void> refresh(ApiClient client) async {
    final account = _account;
    final found = await _find(client);
    // Somebody else may have signed in while the server was answering.
    if (found != null && account == _account) roles.value = found;
  }

  static Future<Map<String, String>?> _find(ApiClient client) async {
    if (ApiClient.accessToken().isEmpty) return {};
    try {
      final items = (await client.v1('GET', '/me/teams'))['items'];
      return {
        if (items is List)
          for (final item in items)
            if (item is Map)
              item['id'].toString(): item['membershipRole'].toString(),
      };
    } on ApiException {
      return null;
    }
  }

  static void update(String teamId, String? role) => roles.value = {
    for (final entry in (roles.value ?? const <String, String>{}).entries)
      if (entry.key != teamId) entry.key: entry.value,
    if (role != null) teamId: role,
  };

  /// Another person may sign in on this phone.
  static void clear() {
    _account++;
    roles.value = null;
  }
}

String teamRoleLabel(String role) => switch (role) {
  'owner' => 'Owner',
  'captain' => 'Captain',
  'manager' => 'Manager',
  _ => 'Player',
};

/// Someone who has an account and belongs to a team.
class TeamMember {
  const TeamMember({
    required this.id,
    required this.userId,
    required this.name,
    required this.username,
    required this.role,
  });

  factory TeamMember.fromJson(Map<String, dynamic> json) => TeamMember(
    id: json['id']?.toString() ?? '',
    userId: json['userId']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    username: json['username']?.toString() ?? '',
    role: json['role']?.toString() ?? 'player',
  );

  final String id;
  final String userId;
  final String name;
  final String username;
  final String role;
}

/// Members and invitations of one team.
class TeamMembersApi {
  const TeamMembersApi(this.client);

  final ApiClient client;

  Future<List<TeamMember>> list(String teamId) async {
    final items = (await client.v1('GET', '/teams/$teamId/members'))['items'];
    return [
      if (items is List)
        for (final item in items)
          if (item is Map<String, dynamic> && item['state'] == 'active')
            TeamMember.fromJson(item),
    ];
  }

  Future<void> setRole(String teamId, String memberId, String role) =>
      client.v1('PATCH', '/teams/$teamId/members/$memberId', {'role': role});

  Future<void> remove(String teamId, String memberId) => client.v1(
    'PATCH',
    '/teams/$teamId/members/$memberId',
    {'state': 'removed'},
  );

  Future<void> leave(String teamId) => client.v1('POST', '/teams/$teamId/leave');

  /// A link for one person. It works once and is valid for 7 days. With
  /// [playerId] the person takes the place of that squad player, and with
  /// [phone] only the owner of that number can use it.
  Future<String> invite(
    String teamId,
    String role, {
    String? playerId,
    String? phone,
  }) async {
    final reply = await client.v1('POST', '/teams/$teamId/invitations', {
      'role': role,
      if (playerId != null) 'playerId': playerId,
      if (phone != null) 'phone': phone,
    });
    final invitation = reply['invitation'];
    final link = invitation is Map ? invitation['inviteUrl']?.toString() : null;
    if (link == null || link.isEmpty) {
      throw const ApiException('Could not create the link. Please try again.');
    }
    return link;
  }
}
