import 'api_client.dart';
import 'fixture.dart';

/// What a league match gives in the points table.
class PointsRules {
  const PointsRules({
    this.win = 2,
    this.tie = 1,
    this.noResult = 1,
    this.loss = 0,
    this.bonusEnabled = false,
    this.bonus = 1,
    this.version = 0,
  });

  factory PointsRules.fromJson(Map<String, dynamic> json) {
    int read(String key, int fallback) =>
        (json[key] as num?)?.toInt() ?? fallback;
    return PointsRules(
      win: read('pointsWin', 2),
      tie: read('pointsTie', 1),
      noResult: read('pointsNoResult', 1),
      loss: read('pointsLoss', 0),
      bonusEnabled: json['bonusEnabled'] == true,
      bonus: read('bonusPoints', 1),
      version: read('version', 0),
    );
  }

  final int win;
  final int tie;
  final int noResult;
  final int loss;
  final bool bonusEnabled;

  /// Extra for the winner of a match that the organiser chose.
  final int bonus;

  /// Goes up with every change, so two people never overwrite each other.
  final int version;

  PointsRules copyWith({
    int? win,
    int? tie,
    int? noResult,
    int? loss,
    bool? bonusEnabled,
    int? bonus,
  }) => PointsRules(
    win: win ?? this.win,
    tie: tie ?? this.tie,
    noResult: noResult ?? this.noResult,
    loss: loss ?? this.loss,
    bonusEnabled: bonusEnabled ?? this.bonusEnabled,
    bonus: bonus ?? this.bonus,
    version: version,
  );

  Map<String, dynamic> toJson() => {
    'pointsWin': win,
    'pointsTie': tie,
    'pointsNoResult': noResult,
    'pointsLoss': loss,
    'bonusEnabled': bonusEnabled,
    'bonusPoints': bonus,
  };

  bool sameAs(PointsRules other) =>
      toJson().toString() == other.toJson().toString();
}

/// Rules of a tournament, and what the table looks like with them.
class PointsRulesView {
  const PointsRulesView({
    required this.rules,
    required this.locked,
    this.rows = const [],
  });

  PointsRulesView.fromJson(Map<String, dynamic> json)
    : rules = PointsRules.fromJson(
        json['rules'] is Map<String, dynamic>
            ? json['rules'] as Map<String, dynamic>
            : const {},
      ),
      locked = json['locked'] == true,
      rows = [
        if (json['rows'] is List)
          for (final row in json['rows'] as List)
            if (row is Map<String, dynamic>) row,
      ];

  /// As saved now, also in a preview.
  final PointsRules rules;

  /// League matches have a result, so a change needs a reason.
  final bool locked;

  /// `teamName`, `position`, `points`, `oldPosition` and `oldPoints`.
  final List<Map<String, dynamic>> rows;
}

class PointsRulesApi {
  const PointsRulesApi(this.client);

  final ApiClient client;

  String _path(String tournamentId, String tail) =>
      '/tournaments/${Uri.encodeComponent(tournamentId)}/$tail';

  /// The saved rules; with [draft] also the table they would give. Saves nothing.
  Future<PointsRulesView> view(String tournamentId, [PointsRules? draft]) async =>
      PointsRulesView.fromJson(
        await client.v1(
          'POST',
          _path(tournamentId, 'rules/preview'),
          draft?.toJson() ?? const {},
        ),
      );

  /// [reason] is needed once league matches have a result.
  Future<PointsRules> save(
    String tournamentId,
    PointsRules rules, {
    String? reason,
  }) async {
    final reply = await client.v1('PATCH', _path(tournamentId, 'rules'), {
      ...rules.toJson(),
      'expectedVersion': rules.version,
      if (reason != null) ...{'recalculate': true, 'reason': reason},
    });
    final saved = reply['rules'];
    if (saved is! Map<String, dynamic>) {
      throw const ApiException('Could not save the rules. Please try again.');
    }
    return PointsRules.fromJson(saved);
  }

  /// League matches between two teams, in schedule order.
  Future<List<Fixture>> leagueMatches(String tournamentId) async {
    final reply = await client.v1('GET', _path(tournamentId, 'fixtures'));
    List<Map<String, dynamic>> list(Object? value) => [
      if (value is List)
        for (final item in value)
          if (item is Map<String, dynamic>) item,
    ];
    final schedule = FixtureList(
      items: list(reply['items']).map(Fixture.fromJson).toList(),
      stages: list(reply['stages']).map(FixtureStage.fromJson).toList(),
    );
    return schedule.items
        .where((f) => f.ready && !f.bye && !schedule.isKnockout(f))
        .toList();
  }

  Future<void> setBonusMatch(
    String tournamentId,
    String fixtureId,
    bool bonus,
  ) => client.v1(
    'PATCH',
    _path(tournamentId, 'fixtures/${Uri.encodeComponent(fixtureId)}'),
    {'bonusEligible': bonus},
  );
}
