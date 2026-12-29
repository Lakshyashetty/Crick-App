import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/fixture.dart';
import '../data/friendly_error.dart';
import '../data/points_rules.dart';
import '../state/app_state.dart';
import 'dispose_on_close.dart';
import 'widgets.dart';

/// The organiser sets what a win, tie, no result and loss give, and which
/// matches give their winner a bonus.
class PointsRulesScreen extends StatefulWidget {
  const PointsRulesScreen({super.key, required this.tournamentId});

  final String tournamentId;

  @override
  State<PointsRulesScreen> createState() => _PointsRulesScreenState();
}

class _PointsRulesScreenState extends State<PointsRulesScreen> {
  late PointsRulesApi _api;
  PointsRulesView? _saved;
  PointsRules _draft = const PointsRules();
  List<Fixture> _matches = const [];
  final Map<String, bool> _bonus = {};
  final Set<String> _switching = {};
  bool _started = false;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _api = PointsRulesApi(AppScope.of(context).repository.client);
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final view = await _api.view(widget.tournamentId);
      List<Fixture> matches;
      try {
        matches = await _api.leagueMatches(widget.tournamentId);
      } on ApiException {
        matches = const []; // Not published yet, so no schedule.
      }
      if (!mounted) return;
      setState(() {
        _saved = view;
        _draft = view.rules;
        _matches = matches;
        _bonus
          ..clear()
          ..addAll({for (final match in matches) match.id: match.bonusEligible});
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
    }
  }

  bool get _changed => _saved != null && !_draft.sameAs(_saved!.rules);

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));

  /// The rules changed on the server, or got their first result, meanwhile.
  Future<void> _failed(Object error) async {
    if (!mounted) return;
    _snack(friendlyError(error));
    if (error is ApiException &&
        const ['RULES_CHANGED', 'RULES_LOCKED'].contains(error.code)) {
      await _load();
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      String? reason;
      if (_saved!.locked) {
        final preview = await _api.view(widget.tournamentId, _draft);
        if (!mounted) return;
        reason = await _askReason(preview.rows);
        if (reason == null) return;
      }
      final rules = await _api.save(
        widget.tournamentId,
        _draft,
        reason: reason,
      );
      if (!mounted) return;
      setState(() {
        _saved = PointsRulesView(rules: rules, locked: _saved!.locked);
        _draft = rules;
      });
      _snack(reason == null ? 'Rules saved.' : 'Points table recalculated.');
    } catch (error) {
      await _failed(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askReason(List<Map<String, dynamic>> rows) {
    final reason = TextEditingController();
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: DisposeOnClose(
          notifiers: [reason],
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              24 + MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Recalculate the points table?',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Matches have already been played. The new rules count for them too.',
                  style: TextStyle(fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 12),
                for (final row in rows) _impact(row),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  maxLength: 200,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Reason for the change',
                    helperText: 'Kept in the record of this tournament.',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                ListenableBuilder(
                  listenable: reason,
                  builder: (_, _) => FilledButton(
                    onPressed: reason.text.trim().length < 3
                        ? null
                        : () => Navigator.pop(sheetContext, reason.text.trim()),
                    child: const Text('Recalculate'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _impact(Map<String, dynamic> row) {
    final moved = row['position'] != row['oldPosition'];
    final same = row['points'] == row['oldPoints'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              moved
                  ? '${row['teamName']} (place ${row['oldPosition']} → ${row['position']})'
                  : '${row['teamName']}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            same
                ? '${row['points']} pts'
                : '${row['oldPoints']} → ${row['points']} pts',
            style: TextStyle(
              fontSize: 13,
              fontWeight: same ? FontWeight.w500 : FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _setBonus(Fixture match, bool value) async {
    setState(() => _switching.add(match.id));
    try {
      await _api.setBonusMatch(widget.tournamentId, match.id, value);
      if (mounted) setState(() => _bonus[match.id] = value);
    } catch (error) {
      if (mounted) _snack(friendlyError(error));
    } finally {
      if (mounted) setState(() => _switching.remove(match.id));
    }
  }

  Future<void> _leave() async {
    if (_busy) {
      _snack('Please wait a moment.');
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('Your changes to the points rules are not saved yet.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    setState(() => _draft = _saved!.rules);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (left, _) {
        if (!left) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Points and bonus')),
        body: saved != null
            ? _form(saved)
            : _error != null
            ? Center(
                child: EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load',
                  body: _error!,
                  action: FilledButton(
                    onPressed: _load,
                    child: const Text('Retry'),
                  ),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
        bottomNavigationBar: saved == null
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                child: SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: _busy || !_changed ? null : _save,
                    child: Text(
                      _busy
                          ? 'Please wait…'
                          : saved.locked
                          ? 'Check the new table'
                          : 'Save rules',
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _form(PointsRulesView saved) {
    final muted = TextStyle(
      fontSize: 12,
      height: 1.45,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    const heading = TextStyle(fontSize: 15, fontWeight: FontWeight.w800);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        const Text('Points for a league match', style: heading),
        const SizedBox(height: 4),
        Text(
          _changed
              ? 'You have changes that are not saved yet.'
              : saved.rules.version == 0
              ? 'These are the standard rules.'
              : 'Saved. Version ${saved.rules.version}.',
          style: muted,
        ),
        const SizedBox(height: 6),
        _points('Win', _draft.win, (v) => _draft.copyWith(win: v)),
        _points('Tie', _draft.tie, (v) => _draft.copyWith(tie: v)),
        _points(
          'No result',
          _draft.noResult,
          (v) => _draft.copyWith(noResult: v),
        ),
        _points('Loss', _draft.loss, (v) => _draft.copyWith(loss: v)),
        if (_draft.loss > _draft.win || _draft.tie > _draft.win)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'A win gives fewer points than a ${_draft.loss > _draft.win ? 'loss' : 'tie'}. '
              'Please check this.',
              style: muted.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const Divider(height: 28),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Bonus for the winner', style: heading),
          subtitle: Text(
            'Only for the league matches you choose. A tie, no result, cancelled '
            'or knockout match gives no bonus. Net run rate does not change.',
            style: muted,
          ),
          value: _draft.bonusEnabled,
          onChanged: _busy
              ? null
              : (value) => setState(
                  () => _draft = _draft.copyWith(bonusEnabled: value),
                ),
        ),
        if (_draft.bonusEnabled) ...[
          _points('Bonus', _draft.bonus, (v) => _draft.copyWith(bonus: v)),
          Text(
            'The winner of a bonus match gets ${_draft.win} + ${_draft.bonus} = '
            '${_draft.win + _draft.bonus} points.',
            style: muted,
          ),
          const SizedBox(height: 18),
          const Text('Bonus matches', style: heading),
          const SizedBox(height: 4),
          Text(
            _matches.isEmpty
                ? 'League matches appear here once the schedule is made.'
                : 'Choose before the match starts. This is saved at once.',
            style: muted,
          ),
          for (final match in _matches) _match(match),
        ],
      ],
    );
  }

  Widget _match(Fixture match) {
    final when = match.scheduledAt;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        '${match.sideName(first: true)} vs ${match.sideName(first: false)}',
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        [
          if (match.round.isNotEmpty) match.round,
          if (!match.upcoming)
            match.status == 'cancelled' ? 'Cancelled' : 'Already started'
          else if (when != null)
            '${when.day}/${when.month}/${when.year}',
        ].join(' · '),
        style: const TextStyle(fontSize: 11.5),
      ),
      value: _bonus[match.id] ?? false,
      onChanged: match.upcoming && !_switching.contains(match.id)
          ? (value) => _setBonus(match, value)
          : null,
    );
  }

  Widget _points(
    String label,
    int value,
    PointsRules Function(int value) change,
  ) {
    void set(int next) => setState(() => _draft = change(next));
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
        IconButton(
          tooltip: 'Less for $label',
          onPressed: _busy || value <= 0 ? null : () => set(value - 1),
          icon: const Icon(Icons.remove_circle_outline_rounded),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          tooltip: 'More for $label',
          onPressed: _busy || value >= 10 ? null : () => set(value + 1),
          icon: const Icon(Icons.add_circle_outline_rounded),
        ),
      ],
    );
  }
}
