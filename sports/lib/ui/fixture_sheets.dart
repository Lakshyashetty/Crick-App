import 'package:flutter/material.dart';

import '../data/fixture.dart';
import 'ground_picker_screen.dart';
import 'registration_status_screen.dart';

enum FixtureAction { score, scorecard, edit, result, remind, cancel }

/// What the organiser can do with one match.
Future<FixtureAction?> showFixtureActions(
  BuildContext context,
  Fixture fixture, {
  required bool canManage,
}) {
  final open = !fixture.finished && fixture.status != 'cancelled';
  final tiles = <(FixtureAction, IconData, String)>[
    if (open && fixture.ready)
      (
        FixtureAction.score,
        Icons.sports_cricket_rounded,
        fixture.live ? 'Continue scoring' : 'Start scoring',
      ),
    if (fixture.matchId.isNotEmpty && (fixture.live || fixture.finished))
      (FixtureAction.scorecard, Icons.list_alt_rounded, 'View scorecard'),
    if (canManage && (fixture.upcoming || !open && !fixture.finished))
      (
        FixtureAction.edit,
        Icons.edit_calendar_rounded,
        open ? 'Change date, time or ground' : 'Reschedule this match',
      ),
    // A scored match keeps the result of its scorecard.
    if (canManage &&
        fixture.ready &&
        !fixture.live &&
        (fixture.matchId.isEmpty || fixture.winnerTeamId.isEmpty))
      (
        FixtureAction.result,
        Icons.emoji_events_outlined,
        fixture.finished ? 'Correct the result' : 'Enter result without scoring',
      ),
    if (canManage && fixture.upcoming && fixture.ready)
      (FixtureAction.remind, Icons.notifications_active_outlined, 'Send reminder to captains'),
    if (canManage && fixture.upcoming)
      (FixtureAction.cancel, Icons.event_busy_rounded, 'Cancel this match'),
  ];
  return showModalBottomSheet<FixtureAction>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '${fixture.sideName(first: true)} vs ${fixture.sideName(first: false)}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            for (final (action, icon, label) in tiles)
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.of(sheetContext).pop(action),
              ),
            if (tiles.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_nothingToDo(fixture)),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Why a match has no actions for this person.
String _nothingToDo(Fixture fixture) {
  if (fixture.status == 'cancelled') return 'This match has been cancelled.';
  if (!fixture.finished) return 'This match opens once both teams are known.';
  final result = fixture.resultText.isEmpty
      ? 'This match has finished'
      : fixture.resultText;
  return '$result. It was not scored in the app, so there is no scorecard.';
}

/// Asks for a date and then a time. Null when the user goes back.
Future<DateTime?> pickMatchTime(BuildContext context, DateTime current) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = await showDatePicker(
    context: context,
    initialDate: current.isBefore(today) ? today : current,
    firstDate: today,
    lastDate: DateTime(now.year + 3),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(current),
  );
  if (time == null) return null;
  return DateTime(day.year, day.month, day.day, time.hour, time.minute);
}

/// New date, time and ground of one match. Null when nothing was saved.
Future<({DateTime? at, String venue})?> showFixtureEditor(
  BuildContext context,
  Fixture fixture, {
  required String city,
}) => showModalBottomSheet<({DateTime? at, String venue})>(
  context: context,
  showDragHandle: true,
  builder: (_) => _FixtureEditor(fixture: fixture, city: city),
);

class _FixtureEditor extends StatefulWidget {
  const _FixtureEditor({required this.fixture, required this.city});

  final Fixture fixture;
  final String city;

  @override
  State<_FixtureEditor> createState() => _FixtureEditorState();
}

class _FixtureEditorState extends State<_FixtureEditor> {
  late DateTime? _at = widget.fixture.scheduledAt;
  late String _venue = widget.fixture.venue;

  Future<void> _pickTime() async {
    final picked = await pickMatchTime(
      context,
      _at ?? DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null && mounted) setState(() => _at = picked);
  }

  Future<void> _pickGround() async {
    final ground = await Navigator.of(context).push<GroundOption>(
      MaterialPageRoute(
        builder: (_) => GroundPickerScreen(city: widget.city, selected: _venue),
      ),
    );
    if (ground != null && mounted) setState(() => _venue = ground.name);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Change match details',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_rounded),
              title: Text(_at == null ? 'Choose date and time' : formatLastDate(_at!)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _pickTime,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.place_outlined),
              title: Text(_venue.isEmpty ? 'Choose ground' : _venue),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _pickGround,
            ),
            const SizedBox(height: 8),
            const Text(
              'Both captains get a message about the change.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop((at: _at, venue: _venue)),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Result entered by hand. `winnerTeamId` is empty for a tie or no result.
Future<({String status, String winnerTeamId})?> showFixtureResult(
  BuildContext context,
  Fixture fixture, {
  required bool knockout,
}) {
  final choices = <(String, String, String)>[
    for (final team in [fixture.teamA, fixture.teamB])
      if (team != null) ('${team.name} won', 'completed', team.id),
    if (!knockout) ('Match tied', 'completed', ''),
    ('No result (rain or abandoned)', 'abandoned', ''),
  ];
  return showDialog<({String status, String winnerTeamId})>(
    context: context,
    // A tap next to the dialog must not look like a saved result.
    barrierDismissible: false,
    builder: (_) => _ResultDialog(choices: choices),
  );
}

class _ResultDialog extends StatefulWidget {
  const _ResultDialog({required this.choices});

  /// Label, status and winning team id.
  final List<(String, String, String)> choices;

  @override
  State<_ResultDialog> createState() => _ResultDialogState();
}

class _ResultDialogState extends State<_ResultDialog> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Enter result'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.choices.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _picked == i
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: _picked == i ? scheme.primary : scheme.onSurfaceVariant,
                ),
                title: Text(widget.choices[i].$1),
                selected: _picked == i,
                onTap: () => setState(() => _picked = i),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _picked == null
              ? null
              : () {
                  final (_, status, winner) = widget.choices[_picked!];
                  Navigator.of(context).pop((status: status, winnerTeamId: winner));
                },
          child: const Text('Save result'),
        ),
      ],
    );
  }
}
