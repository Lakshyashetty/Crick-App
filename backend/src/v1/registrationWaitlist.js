import { createHmac, randomBytes } from 'node:crypto';
import { ApiError, sha256 } from './http.js';
import { publicTournament } from './projections.js';

const DAY_MS = 24 * 60 * 60 * 1000;
const INVITE_DAYS = 30;
const ACTIVE_TOURNAMENT = ['published', 'in_progress'];
const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;

export const isPlayerRegistered = (rosterRow) => Boolean(rosterRow?.linked_user_id);
export const missingPlayers = (roster) => (roster || []).filter((r) => !isPlayerRegistered(r));

const players = (count) => `${count} player${count === 1 ? '' : 's'}`;

/** 409 shown when a squad still has players without an account. */
export function playersPending(missing) {
  const names = missing.slice(0, 3).map((p) => p.name || 'Player').join(', ');
  const more = missing.length > 3 ? ` and ${missing.length - 3} more` : '';
  return ApiError.conflict(
    'PLAYERS_PENDING',
    `Not registered on ActiScore yet: ${names}${more}. Every player must register first.`,
    { missing: missing.map((p) => ({ playerId: p.player_id, name: p.name || '' })) },
  );
}

/** Turns a failed player link into a clear message for the person joining. */
export function assertPlayerLinked(result) {
  if (!result?.error) return;
  if (result.error === 'PLAYER_ALREADY_LINKED') {
    throw ApiError.conflict(
      'PLAYER_ALREADY_LINKED',
      'This player is already registered with another account. Please check with your team captain.',
    );
  }
  if (result.error === 'ACCOUNT_ALREADY_LINKED') {
    throw ApiError.conflict(
      'ACCOUNT_ALREADY_LINKED',
      'Your account is already registered for another player in this team.',
    );
  }
  throw ApiError.conflict('INVITE_INVALID', 'This invitation is no longer valid');
}

/**
 * After a player accepted their own link: re-check the team's entries and
 * return what the app shows. Empty for ordinary team invitations.
 */
export async function afterPlayerJoined(store, waitlist, accepted) {
  const invitation = accepted.invitation;
  if (!invitation?.player_id) return {};
  await waitlist?.syncTeam(invitation.team_id);
  const [player, registration] = await Promise.all([
    store.getPlayer(invitation.player_id),
    invitation.registration_id ? store.getTournamentRegistration(invitation.registration_id) : null,
  ]);
  const tournament = registration ? await store.getTournament(registration.tournament_id) : null;
  return {
    player: player ? { id: player.id, name: player.name || '' } : null,
    ...(tournament ? { tournament: publicTournament(tournament) } : {}),
  };
}

/** Text for every registration notification (in-app and WhatsApp). */
export function registrationMessage(kind, { team, tournament, missing = 0, note = '' }) {
  const because = note ? ` Note from the organiser: ${note}` : '';
  const texts = {
    submitted: ['New team entry', `${team} has entered ${tournament}. Please review the entry.`],
    approved: ['Entry approved', `${team} is confirmed for ${tournament}.${because}`],
    rejected: ['Entry not accepted', `${team} was not accepted for ${tournament}.${because}`],
    waitlisted: ['Moved to the waiting list', `${team} is on the waiting list for ${tournament}.${because}`],
    completed: [
      'All players registered',
      `All players in ${team} are now registered. Your entry for ${tournament} has been sent to the organiser for approval.`,
    ],
    completed_full: [
      'All players registered',
      `All players in ${team} are now registered. ${tournament} is currently full, so your team remains on the waiting list.`,
    ],
    slot_open: [
      'A slot is available',
      `A slot has opened in ${tournament}. The entry for ${team} has been sent to the organiser for approval.`,
    ],
    reminder: [
      'Registration closes soon',
      `Entries for ${tournament} close in less than 24 hours. ${players(missing)} in ${team} still ${missing === 1 ? 'needs' : 'need'} to register on ActiScore.`,
    ],
    expired: [
      'Entry closed',
      `Entries for ${tournament} have closed. ${team} could not be entered because ${players(missing)} had not registered on ActiScore.`,
    ],
  };
  const [title, message] = texts[kind] || ['', ''];
  return { title, message };
}

/**
 * Waiting list for tournament entries. A team goes to the organiser only when
 * every squad player has their own account; until then it takes no slot.
 * All status changes are conditional updates, so several servers (or two
 * players joining together) can never move or notify the same team twice.
 */
export function createRegistrationWaitlist({
  store,
  outbox = null,
  now = () => Date.now(),
  secret = '',
  publicBase = '',
}) {
  const capacityOf = (t) => Number(t.capacity || 0) || Number(t.team_target || 0) || 0;
  const closed = (t) =>
    t.registration_closes_at != null && Number(t.registration_closes_at) <= now();

  /**
   * Sends saved notifications without keeping the person waiting. They are
   * already stored, so the sweep delivers anything a restart left behind.
   */
  let delivering = null;
  let deliverAgain = false;
  function deliver() {
    deliverAgain = true;
    delivering ??= (async () => {
      try {
        while (deliverAgain) {
          deliverAgain = false;
          await outbox.drain({ limit: 10 });
        }
      } catch {
        // The sweep tries again.
      } finally {
        delivering = null;
      }
    })();
    return delivering;
  }

  async function notify(kind, tournament, reg, { recipient, dedupe = '', missing = 0, note = '', team: known } = {}) {
    if (!outbox) return;
    try {
      const team = known || (await store.getTeam(reg.team_id));
      const toOrganiser = kind === 'submitted';
      const recipientUserId =
        recipient ||
        (toOrganiser
          ? tournament.owner_user_id || tournament.created_by
          : reg.submitted_by || team?.owner_user_id);
      if (!recipientUserId) return;
      const text = registrationMessage(kind, {
        team: team?.name || 'Your team',
        tournament: tournament.name || 'the tournament',
        missing,
        note,
      });
      await outbox.enqueue({
        eventType: `tournament.registration_${kind}`,
        aggregateType: 'tournament',
        aggregateId: tournament.id,
        recipientUserId,
        payload: {
          category: 'tournaments',
          entityId: tournament.id,
          registrationId: reg.id,
          teamId: reg.team_id,
          teamName: team?.name || '',
          note,
          ...text,
        },
        dedupeKey: `tournament.registration_${kind}:${reg.id}${dedupe ? `:${dedupe}` : ''}`,
      });
      deliver();
    } catch {
      // Notification failures never block registration operations.
    }
  }

  /** Status a brand new registration starts with. */
  async function initialState(tournament, teamId, playerIds) {
    const rows = await store.listPlayerLinks(teamId, playerIds);
    const linked = new Set(rows.map((r) => r.player_id));
    if (playerIds.some((id) => !linked.has(id))) {
      return { status: 'waitlisted', wait_reason: 'players', completed_at: null };
    }
    const full = await isFull(tournament);
    return {
      status: full ? 'waitlisted' : 'submitted',
      wait_reason: full ? 'full' : '',
      completed_at: now(),
    };
  }

  /** No free slot, or other ready teams are already queued for the next one. */
  async function isFull(tournament) {
    const cap = capacityOf(tournament);
    if (cap <= 0) return false;
    const [approved, queue] = await Promise.all([
      store.countApprovedRegistrations(tournament.id),
      store.listFullWaitlist(tournament.id),
    ]);
    return approved >= cap || queue.length > 0;
  }

  /** Gives free slots to ready teams, the team that completed first goes first. */
  async function promoteNext(tournamentId) {
    const tournament = await store.getTournament(tournamentId);
    if (!tournament || !ACTIVE_TOURNAMENT.includes(tournament.state)) return 0;
    const queue = await store.listFullWaitlist(tournamentId);
    if (!queue.length) return 0;
    const cap = capacityOf(tournament);
    let free = queue.length;
    if (cap > 0) {
      const taken =
        (await store.countApprovedRegistrations(tournamentId)) +
        (await store.countSubmittedRegistrations(tournamentId));
      free = Math.max(0, cap - taken);
    }
    let moved = 0;
    for (const reg of queue.slice(0, free)) {
      const row = await store.moveRegistration(reg.id, {
        fromStatus: 'waitlisted',
        fromReason: 'full',
        status: 'submitted',
        waitReason: '',
        completedAt: Number(reg.completed_at),
        timestamp: now(),
      });
      if (!row) continue;
      moved += 1;
      await notify('slot_open', tournament, row, { dedupe: String(row.updated_at) });
      await notify('submitted', tournament, row, { dedupe: String(row.completed_at) });
    }
    return moved;
  }

  /** Re-checks one entry after its squad or its players changed. */
  async function syncRegistration(registrationId, { team } = {}) {
    const [reg, roster] = await Promise.all([
      store.getTournamentRegistration(registrationId),
      store.listRegistrationRoster(registrationId),
    ]);
    if (!reg || !reg.players_required) return reg;
    const ready = roster.length >= 2 && missingPlayers(roster).length === 0;
    const waiting = reg.status === 'waitlisted' && reg.wait_reason === 'players';

    if (waiting && ready) {
      const tournament = await store.getTournament(reg.tournament_id);
      if (!tournament || !ACTIVE_TOURNAMENT.includes(tournament.state) || closed(tournament)) return reg;
      await promoteNext(tournament.id);
      const full = await isFull(tournament);
      const row = await store.moveRegistration(reg.id, {
        fromStatus: 'waitlisted',
        fromReason: 'players',
        status: full ? 'waitlisted' : 'submitted',
        waitReason: full ? 'full' : '',
        completedAt: now(),
        timestamp: now(),
      });
      if (!row) return store.getTournamentRegistration(reg.id);
      const dedupe = String(row.completed_at);
      await Promise.all([
        notify(full ? 'completed_full' : 'completed', tournament, row, { dedupe, team }),
        full ? null : notify('submitted', tournament, row, { dedupe, team }),
      ]);
      return row;
    }

    const wasReady =
      reg.status === 'submitted' || (reg.status === 'waitlisted' && reg.wait_reason === 'full');
    if (wasReady && !ready) {
      const row = await store.moveRegistration(reg.id, {
        fromStatus: reg.status,
        fromReason: reg.wait_reason || '',
        status: 'waitlisted',
        waitReason: 'players',
        completedAt: null,
        timestamp: now(),
      });
      await promoteNext(reg.tournament_id);
      return row || store.getTournamentRegistration(reg.id);
    }
    return reg;
  }

  /** A player of this team joined or left: re-check the team's open entries. */
  async function syncTeam(teamId, options) {
    for (const reg of await store.listOpenPlayerRegistrations(teamId)) {
      await syncRegistration(reg.id, options);
    }
  }

  /** Never let a follow-up check fail a request that already succeeded. */
  async function syncTeamSafely(teamId, options) {
    try {
      await syncTeam(teamId, options);
    } catch {
      // The periodic sweep repeats the check.
    }
  }

  /**
   * One personal link per player. The same link is returned every time, so an
   * older message keeps working.
   */
  async function playerInvites(reg, squad, invitedBy) {
    const timestamp = now();
    const ids = squad.map((player) => player.player_id);
    const existing = new Map(
      (await store.listPlayerInvitations(reg.id, ids, timestamp + 3 * DAY_MS)).map((i) => [i.player_id, i]),
    );
    return Promise.all(
      squad.map(async (player) => {
        const id = rid('inv');
        const invitation =
          existing.get(player.player_id) ||
          (await store.createTeamInvitation({
            id,
            team_id: reg.team_id,
            role: 'player',
            token_hash: sha256(inviteToken(id)),
            invited_by: invitedBy,
            expires_at: timestamp + INVITE_DAYS * DAY_MS,
            created_at: timestamp,
            player_id: player.player_id,
            registration_id: reg.id,
          }));
        return {
          playerId: player.player_id,
          name: player.name || '',
          inviteUrl: `${publicBase}/invite/team/${inviteToken(invitation.id)}`,
          expiresAt: Number(invitation.expires_at),
        };
      }),
    );
  }

  function inviteToken(invitationId) {
    return createHmac('sha256', String(secret)).update(`player-invite:${invitationId}`).digest('base64url');
  }

  /**
   * Runs every minute from the server: closes entries on the last date, sends
   * the 24 hour reminder and repeats any check that was missed.
   */
  async function sweep() {
    const timestamp = now();
    await store.closeDueRegistrations(timestamp);
    for (const reg of await store.listWaitingWithDeadline(timestamp + DAY_MS)) {
      const tournament = await store.getTournament(reg.tournament_id);
      if (!tournament) continue;
      const closesAt = Number(tournament.registration_closes_at);
      const missing = missingPlayers(await store.listRegistrationRoster(reg.id)).length;
      if (closesAt <= timestamp) {
        const row = await store.moveRegistration(reg.id, {
          fromStatus: 'waitlisted',
          fromReason: 'players',
          status: 'rejected',
          waitReason: 'deadline',
          completedAt: null,
          timestamp,
        });
        if (row) await notify('expired', tournament, row, { missing });
      } else if (missing > 0 && Number(reg.created_at) < closesAt - DAY_MS) {
        await notify('reminder', tournament, reg, { missing, dedupe: String(closesAt) });
      }
    }
    for (const reg of await store.listReadyWaitingRegistrations()) await syncRegistration(reg.id);
    for (const id of await store.listTournamentsWithFullWaitlist()) await promoteNext(id);
    if (outbox) await deliver();
  }

  return {
    notify,
    initialState,
    promoteNext,
    syncRegistration,
    syncTeam: syncTeamSafely,
    playerInvites,
    isClosed: closed,
    sweep,
  };
}
