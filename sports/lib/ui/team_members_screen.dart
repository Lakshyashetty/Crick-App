import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/team_access.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// The whole message a captain sends, so the person knows what the link is.
String teamInviteText(String team, String role, String link) =>
    'You are invited to join $team on ActiScore as '
    '${teamRoleLabel(role).toLowerCase()}.\n'
    'Open this link, or paste it in the app under Teams, '
    '"Have a link? Open it here":\n$link\n'
    'The link works once and is valid for 7 days.';

Future<bool> confirmTeamAction(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// People with an account in this team. The owner, captain and manager can
/// invite, change roles and remove.
class TeamMembersScreen extends StatefulWidget {
  const TeamMembersScreen({super.key, required this.team});

  final Team team;

  @override
  State<TeamMembersScreen> createState() => _TeamMembersScreenState();
}

class _TeamMembersScreenState extends State<TeamMembersScreen> {
  List<TeamMember> _members = [];
  String? _error;
  bool _loading = true;
  bool _busy = false;
  bool _started = false;

  TeamMembersApi get _api =>
      TeamMembersApi(AppScope.of(context).repository.client);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final members = await _api.list(widget.team.id);
      if (!mounted) return;
      setState(() {
        _members = members;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(error, 'Could not load the members.');
        _loading = false;
      });
    }
  }

  void _snack(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _change(Future<String> Function(TeamMembersApi api) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final message = await action(_api);
      if (mounted) _snack(message);
    } catch (error) {
      if (mounted) _snack(friendlyError(error));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  Future<void> _invite() async {
    final role = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Invite as',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            for (final (role, icon, about) in const [
              ('player', Icons.sports_cricket_rounded, 'Joins the squad'),
              ('captain', Icons.star_rounded, 'Can change the team and players'),
              ('manager', Icons.badge_rounded, 'Can change the team and players'),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(teamRoleLabel(role)),
                subtitle: Text(about),
                onTap: () => Navigator.pop(sheetContext, role),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (role == null || !mounted) return;
    await _change((api) async {
      final link = await api.invite(widget.team.id, role);
      await Clipboard.setData(
        ClipboardData(text: teamInviteText(widget.team.name, role, link)),
      );
      return 'Invitation copied. Paste it in WhatsApp for one person.';
    });
  }

  Future<void> _remove(TeamMember member) async {
    final sure = await confirmTeamAction(
      context,
      title: 'Remove ${member.name}?',
      body: '${member.name} can no longer open or change ${widget.team.name}. '
          'Their name stays in the squad until you remove the player.',
      action: 'Remove',
    );
    if (!sure || !mounted) return;
    await _change((api) async {
      await api.remove(widget.team.id, member.id);
      return '${member.name} was removed from the team';
    });
  }

  Widget _tile(TeamMember member, String myId) {
    final mine = member.userId == myId;
    final canEdit =
        TeamAccess.canEdit(widget.team.id) && !mine && member.role != 'owner';
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Text(
            member.name.isEmpty ? '?' : member.name.substring(0, 1).toUpperCase(),
          ),
        ),
        title: Text(
          '${member.name.isEmpty ? 'Player' : member.name}${mine ? ' (you)' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: member.username.isEmpty ? null : Text('@${member.username}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Pill(text: teamRoleLabel(member.role), color: AppColors.teal),
            if (canEdit)
              PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: (value) => value == 'remove'
                    ? _remove(member)
                    : _change((api) async {
                        await api.setRole(widget.team.id, member.id, value);
                        return '${member.name} is now ${teamRoleLabel(value).toLowerCase()}';
                      }),
                itemBuilder: (_) => [
                  for (final role in const ['captain', 'manager', 'player'])
                    if (role != member.role)
                      PopupMenuItem(
                        value: role,
                        child: Text('Make ${teamRoleLabel(role).toLowerCase()}'),
                      ),
                  const PopupMenuItem(
                    value: 'remove',
                    child: Text('Remove from team'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = AppScope.of(context).v1User?.id ?? '';
    final canInvite = TeamAccess.canEdit(widget.team.id);
    return Scaffold(
      appBar: AppBar(title: const Text('Members')),
      floatingActionButton: canInvite && !_loading
          ? FloatingActionButton.extended(
              heroTag: null,
              onPressed: _busy ? null : _invite,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Invite'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Members not available',
              body: _error!,
              action: FilledButton(onPressed: _load, child: const Text('Try again')),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                children: [
                  Text(
                    'People who joined ${widget.team.name} with their own account.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final member in _members) _tile(member, myId),
                ],
              ),
            ),
    );
  }
}
