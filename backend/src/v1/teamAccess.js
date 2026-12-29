import { isAdmin } from './policy.js';
import { ApiError } from './http.js';

const STAFF = new Set(['owner', 'captain', 'manager']);

/**
 * Role of a person who may change this team (admin, owner, captain, manager),
 * or null. A team without an owner can only be changed by an admin.
 */
export async function teamStaffRole({ store, user, team }) {
  if (!user?.sub || !team) return null;
  if (isAdmin(user)) return 'admin';
  if (team.owner_user_id && team.owner_user_id === user.sub) return 'owner';
  const membership = await store.findActiveTeamMembership(team.id, user.sub);
  return membership && STAFF.has(membership.role) ? membership.role : null;
}

/** Loads a team that this person may change. */
export async function requireTeamStaff({ store, user, teamId, message }) {
  const team = await store.getTeam(String(teamId));
  if (!team) throw ApiError.notFound('Team not found');
  const role = await teamStaffRole({ store, user, team });
  if (!role) {
    throw ApiError.forbidden(message || 'Only the owner, captain or manager can change this team.');
  }
  return { team, role };
}

/**
 * One person plays for one team in a tournament.
 * [userIds] are the accounts of the players [teamId] wants to enter.
 */
export async function assertFreeForTournament({ store, tournament, teamId, userIds, self = false }) {
  if (!userIds.length) return;
  const clashes = await store.listPlayersInOtherTeams(tournament.id, teamId, userIds);
  if (!clashes.length) return;
  const { team_name: other, name } = clashes[0];
  throw ApiError.conflict(
    'PLAYER_IN_OTHER_TEAM',
    self
      ? `You already play for ${other} in ${tournament.name}. A player can be in one team only.`
      : `${name || 'A player'} already plays for ${other} in this tournament. A player can be in one team only.`,
    { players: clashes.map((c) => ({ name: c.name || '', team: c.team_name || '' })) },
  );
}
