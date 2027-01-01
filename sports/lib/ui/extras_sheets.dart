import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/match_details.dart';
import '../domain/ball_input.dart';
import 'flow_widgets.dart';
import 'start_match_shared.dart';

/// "1 run", "3 runs".
String runsInWords(int runs) => runs == 1 ? '1 run' : '$runs runs';

/// A small field for a number of runs.
class RunsField extends StatelessWidget {
  const RunsField({
    super.key,
    required this.controller,
    this.onDone,
    this.autofocus = true,
  });

  final TextEditingController controller;
  final VoidCallback? onDone;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 76,
    child: TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(2),
      ],
      onSubmitted: onDone == null ? null : (_) => onDone!(),
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      decoration: const InputDecoration(
        hintText: '0',
        isDense: true,
        contentPadding: EdgeInsets.symmetric(vertical: 10),
      ),
    ),
  );
}

/// Asks for any number of runs. [check] answers what is wrong with a number.
Future<int?> askRuns(
  BuildContext context, {
  required String title,
  String note = '',
  String? Function(int runs)? check,
}) => showFlowSheet<int>(
  context,
  builder: (_) => _RunsSheet(title: title, note: note, check: check),
);

class _RunsSheet extends StatefulWidget {
  const _RunsSheet({required this.title, required this.note, this.check});

  final String title;
  final String note;
  final String? Function(int runs)? check;

  @override
  State<_RunsSheet> createState() => _RunsSheetState();
}

class _RunsSheetState extends State<_RunsSheet> {
  final _runs = TextEditingController();
  String? _wrong;

  @override
  void dispose() {
    _runs.dispose();
    super.dispose();
  }

  void _done() {
    final runs = int.tryParse(_runs.text);
    final wrong = runs == null ? 'Enter runs scored' : widget.check?.call(runs);
    if (wrong != null) return setState(() => _wrong = wrong);
    Navigator.pop(context, runs);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FlowSheetTitle(widget.title),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          RunsField(key: const Key('runs'), controller: _runs, onDone: _done),
          const SizedBox(width: 10),
          const Text('Runs', style: TextStyle(fontSize: 15)),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
        child: _wrong != null
            ? Text(
                _wrong!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.error,
                ),
              )
            : FlowSmallPrint(widget.note, align: TextAlign.center),
      ),
      FlowSplitBar(
        quiet: 'Cancel',
        onQuiet: () => Navigator.pop(context),
        label: 'Ok',
        onPressed: _done,
      ),
    ],
  );
}

/// A wide or a no-ball with the runs taken on it. [onRules] opens the match
/// rules and answers the new ones.
Future<BallInput?> chooseWideOrNoBall(
  BuildContext context, {
  required bool noBall,
  required MatchRules rules,
  required Future<MatchRules?> Function() onRules,
}) => showFlowSheet<BallInput>(
  context,
  builder: (_) =>
      _WideOrNoBallSheet(noBall: noBall, rules: rules, onRules: onRules),
);

class _WideOrNoBallSheet extends StatefulWidget {
  const _WideOrNoBallSheet({
    required this.noBall,
    required this.rules,
    required this.onRules,
  });

  final bool noBall;
  final MatchRules rules;
  final Future<MatchRules?> Function() onRules;

  @override
  State<_WideOrNoBallSheet> createState() => _WideOrNoBallSheetState();
}

class _WideOrNoBallSheetState extends State<_WideOrNoBallSheet> {
  late MatchRules _rules = widget.rules;

  /// The runs of a no-ball, while its source is asked for.
  int? _more;
  bool _boundary = true;

  String get _short => widget.noBall ? 'NB' : 'WD';

  Future<void> _choose(int? runs) async {
    final more =
        runs ??
        await askRuns(
          context,
          title: widget.noBall ? 'Runs on the no ball' : 'Runs on the wide',
          note: 'Without the run for the ball itself.',
          check: (runs) => runs > 20 ? 'That is more than 20 runs' : null,
        );
    if (more == null || !mounted) return;
    if (widget.noBall && more > 0) {
      setState(() {
        _more = more;
        _boundary = more == 4 || more == 6;
      });
    } else {
      _done(more);
    }
  }

  void _done(int more, {String? via}) => Navigator.pop(
    context,
    widget.noBall
        ? BallInput.noBall(more, _rules, boundary: _boundary, via: via)
        : BallInput.wide(more, _rules),
  );

  @override
  Widget build(BuildContext context) {
    final base = widget.noBall ? _rules.noBallRuns : _rules.wideRuns;
    final more = _more;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FlowSheetTitle(
            '${widget.noBall ? 'No ball' : 'Wide ball'} (${runsInWords(base)})',
            trailing: IconButton(
              tooltip: 'Match rules',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.settings_outlined, size: 22),
              onPressed: () async {
                final rules = await widget.onRules();
                if (rules != null && mounted) setState(() => _rules = rules);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 4,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.9,
              children: [
                for (var runs = 0; runs <= 6; runs++)
                  _RunKey(
                    '$_short + $runs',
                    chosen: more == runs,
                    onTap: () => _choose(runs),
                  ),
                _RunKey(
                  more != null && more > 6 ? '$_short + $more' : '+',
                  chosen: more != null && more > 6,
                  onTap: () => _choose(null),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: more == null
                ? const SizedBox(width: double.infinity, height: 8)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Column(
                      children: [
                        if (more == 4 || more == 6)
                          FlowCheck(
                            label: 'Boundary',
                            value: _boundary,
                            onChanged: (on) => setState(() => _boundary = on),
                          ),
                        Wrap(
                          spacing: 22,
                          children: [
                            for (final (label, via) in const [
                              ('From Bat', null),
                              ('Bye', 'bye'),
                              ('Leg Bye', 'legBye'),
                            ])
                              FlowRadio(
                                label: label,
                                selected: false,
                                onTap: () => _done(more, via: via),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _RunKey extends StatelessWidget {
  const _RunKey(this.label, {required this.onTap, this.chosen = false});

  final String label;
  final VoidCallback onTap;
  final bool chosen;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      minimumSize: Size.zero,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      foregroundColor: flowTeal,
      backgroundColor: chosen ? flowTeal.withValues(alpha: 0.16) : null,
      side: BorderSide(color: flowTeal, width: chosen ? 1.8 : 1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
    ),
    child: FittedBox(
      child: Text(
        label,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// Byes or leg byes. [keeperName] is shown for byes; [onKeeper] changes it and
/// answers the new name.
Future<int?> chooseByes(
  BuildContext context, {
  required bool leg,
  String keeperName = '',
  Future<String?> Function()? onKeeper,
}) => showFlowSheet<int>(
  context,
  builder: (_) => _ByesSheet(leg: leg, keeperName: keeperName, onKeeper: onKeeper),
);

class _ByesSheet extends StatefulWidget {
  const _ByesSheet({
    required this.leg,
    required this.keeperName,
    required this.onKeeper,
  });

  final bool leg;
  final String keeperName;
  final Future<String?> Function()? onKeeper;

  @override
  State<_ByesSheet> createState() => _ByesSheetState();
}

class _ByesSheetState extends State<_ByesSheet> {
  late String _keeper = widget.keeperName;
  final _other = TextEditingController();
  int _runs = 1;
  String? _wrong;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  void _done() {
    final typed = _other.text.trim();
    final runs = typed.isEmpty ? _runs : int.parse(typed);
    if (runs < 1 || runs > 20) {
      return setState(() => _wrong = 'Enter runs from 1 to 20');
    }
    Navigator.pop(context, runs);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FlowSheetTitle(widget.leg ? 'Leg bye runs' : 'Bye runs'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (final runs in const [1, 2, 3, 4])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 9),
                  child: SizedBox(
                    height: 46,
                    child: _RunKey(
                      '$runs',
                      chosen: _other.text.isEmpty && _runs == runs,
                      onTap: () => setState(() {
                        _runs = runs;
                        _wrong = null;
                        _other.clear();
                        FocusScope.of(context).unfocus();
                      }),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: SizedBox(
                height: 46,
                child: TextField(
                  key: const Key('other-runs'),
                  controller: _other,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  onChanged: (_) => setState(() => _wrong = null),
                  decoration: const InputDecoration(
                    hintText: '5',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      if (_wrong != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            _wrong!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (!widget.leg && widget.onKeeper != null)
        KeeperLine(
          name: _keeper,
          onChange: () async {
            final name = await widget.onKeeper!();
            if (name != null && mounted) setState(() => _keeper = name);
          },
        ),
      const SizedBox(height: 16),
      FlowSplitBar(
        quiet: 'Cancel',
        onQuiet: () => Navigator.pop(context),
        label: 'Ok',
        onPressed: _done,
      ),
    ],
  );
}

/// The wicket keeper with a link to change them.
class KeeperLine extends StatelessWidget {
  const KeeperLine({
    super.key,
    required this.name,
    required this.onChange,
    this.role = 'Wicket keeper',
  });

  final String name;
  final VoidCallback onChange;
  final String role;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
    child: Row(
      children: [
        Icon(Icons.sports_handball_rounded, size: 18, color: flowMuted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name.isEmpty ? '$role not chosen' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: name.isEmpty ? flowMuted : flowText,
            ),
          ),
        ),
        TextButton(
          onPressed: onChange,
          child: Text(name.isEmpty ? 'Choose' : 'Change'),
        ),
      ],
    ),
  );
}
