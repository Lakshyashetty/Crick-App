import 'package:flutter/material.dart';

String _pts(int value) => value == 1 ? '1 point' : '$value points';

/// Where the points of one team come from, match by match. [row] is a row of
/// the server's points table.
Future<void> showPointsBreakdown(
  BuildContext context,
  Map<String, dynamic> row,
) {
  int read(Map<dynamic, dynamic> from, String key) =>
      (from[key] as num?)?.toInt() ?? 0;
  final matches = [
    if (row['matches'] is List)
      for (final match in row['matches'] as List)
        if (match is Map) match,
  ];
  final bonus = read(row, 'bonusPoints');
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final muted = Theme.of(sheetContext).colorScheme.onSurfaceVariant;
      return SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              row['teamName']?.toString() ?? 'Team',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              bonus == 0
                  ? _pts(read(row, 'points'))
                  : '${_pts(read(row, 'points'))}: ${read(row, 'basePoints')} from '
                        'results and $bonus bonus',
              style: TextStyle(fontSize: 13, color: muted),
            ),
            const SizedBox(height: 12),
            if (matches.isEmpty)
              Text(
                'No league match has a result yet.',
                style: TextStyle(fontSize: 13, color: muted),
              ),
            for (final match in matches)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${switch (match['result']) {
                          'won' => 'Won against',
                          'lost' => 'Lost to',
                          'tied' => 'Tied with',
                          _ => 'No result against',
                        }} ${match['opponentName'] ?? 'Team'}',
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      read(match, 'bonus') == 0
                          ? '${read(match, 'base')}'
                          : '${read(match, 'base')} + ${read(match, 'bonus')} bonus',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
