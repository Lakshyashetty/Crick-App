/// A team as it appears in a schedule.
class FixtureTeam {
  const FixtureTeam({required this.id, required this.name, this.shortName = ''});

  final String id;
  final String name;
  final String shortName;

  static FixtureTeam? fromJson(Object? json) {
    if (json is! Map || json['id'] == null) return null;
    return FixtureTeam(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? 'Team',
      shortName: json['shortName']?.toString() ?? '',
    );
  }
}

/// One match of a tournament schedule.
class Fixture {
  const Fixture({
    required this.id,
    required this.stageId,
    required this.round,
    required this.slot,
    required this.teamA,
    required this.teamB,
    required this.bye,
    required this.placeholder,
    required this.scheduledAt,
    required this.venue,
    required this.status,
    required this.matchId,
    required this.winnerTeamId,
    required this.resultText,
    this.bonusEligible = false,
  });

  factory Fixture.fromJson(Map<String, dynamic> json) {
    final at = (json['scheduledAt'] as num?)?.toInt();
    return Fixture(
      id: json['id']?.toString() ?? '',
      stageId: json['stageId']?.toString() ?? '',
      round: json['round']?.toString() ?? '',
      slot: (json['slot'] as num?)?.toInt() ?? 0,
      teamA: FixtureTeam.fromJson(json['teamA']),
      teamB: FixtureTeam.fromJson(json['teamB']),
      bye: json['bye'] == true,
      placeholder: json['placeholder']?.toString() ?? '',
      scheduledAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
      venue: json['venue']?.toString() ?? '',
      status: json['status']?.toString() ?? 'draft',
      matchId: json['matchId']?.toString() ?? '',
      winnerTeamId: json['winnerTeamId']?.toString() ?? '',
      resultText: json['resultText']?.toString() ?? '',
      bonusEligible: json['bonusEligible'] == true,
    );
  }

  final String id;
  final String stageId;
  final String round;
  final int slot;
  final FixtureTeam? teamA;
  final FixtureTeam? teamB;

  /// The team rests in this round, so there is no match.
  final bool bye;
  final String placeholder;
  final DateTime? scheduledAt;
  final String venue;
  final String status;
  final String matchId;
  final String winnerTeamId;
  final String resultText;

  /// The winner gets the bonus of the tournament's points rules.
  final bool bonusEligible;

  bool get ready => teamA != null && teamB != null;
  bool get live => status == 'live';
  bool get finished => status == 'completed' || status == 'abandoned';
  bool get upcoming => !bye && (status == 'scheduled' || status == 'draft');

  /// Team name, or where the team will come from ("Winner of Semi-final 1").
  String sideName({required bool first}) {
    final team = first ? teamA : teamB;
    if (team != null) return team.name;
    final parts = placeholder.split(' vs ');
    if (parts.length == 2) return parts[first ? 0 : 1];
    return 'To be decided';
  }

  String get statusLabel => switch (status) {
    'live' => 'LIVE',
    'completed' => 'RESULT',
    'abandoned' => 'NO RESULT',
    'cancelled' => 'CANCELLED',
    'scheduled' => 'UPCOMING',
    _ => 'TIME NOT SET',
  };

  /// "Tigers won", the scored result text, or empty before the match.
  String get outcome {
    if (resultText.isNotEmpty) return resultText;
    if (status != 'completed') return '';
    for (final team in [teamA, teamB]) {
      if (team != null && team.id == winnerTeamId) return '${team.name} won';
    }
    return 'Match tied';
  }
}

/// One published draw: a league, a knockout or a single match.
class FixtureStage {
  const FixtureStage({required this.id, required this.name, required this.format});

  factory FixtureStage.fromJson(Map<String, dynamic> json) => FixtureStage(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? 'Matches',
    format: json['format']?.toString() ?? '',
  );

  final String id;
  final String name;
  final String format;

  bool get knockout => format == 'knockout';
}

class FixtureList {
  const FixtureList({this.items = const [], this.stages = const []});

  final List<Fixture> items;
  final List<FixtureStage> stages;

  bool isKnockout(Fixture fixture) =>
      stages.any((stage) => stage.id == fixture.stageId && stage.knockout);
}
