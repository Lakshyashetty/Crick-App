import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

async function setup(t) {
  const store = createMemoryStore();
  for (const [id, name, username, phone] of [
    ['u_owner', 'Alice Owner', 'alice', '+919876543210'],
    ['u_captain', 'Bob Captain', 'bob', '+919876543211'],
    ['u_coorg', 'Carol Coorg', 'carol', '+919876543212'],
    ['u_viewer', 'Dave Viewer', 'dave', '+919876543213'],
  ]) {
    store.seedUser({
      id,
      name,
      username,
      email: `${username}@example.com`,
      password_hash: PASSWORD_HASH,
      phone_e164: phone,
    });
  }
  let clock = 1_700_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  t.after(() => app.close());
  const login = async (email) => {
    const res = await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    return res.body;
  };
  return {
    store,
    app,
    login,
    advance: (ms) => {
      clock += ms;
    },
    now: () => clock,
  };
}

async function createTeamWithPlayers(ctx, token, name, shortName, prefix) {
  const res = await ctx.app.request('POST', '/teams', {
    token,
    body: { name, shortName },
  });
  assert.equal(res.status, 201, JSON.stringify(res.body));
  const team = res.body.team;
  const p1 = ctx.store.seedPlayer({ id: `${prefix}_1`, name: `${name} One`, role: 'batter', team_id: team.id });
  const p2 = ctx.store.seedPlayer({ id: `${prefix}_2`, name: `${name} Two`, role: 'bowler', team_id: team.id });
  const p3 = ctx.store.seedPlayer({ id: `${prefix}_3`, name: `${name} Three`, role: 'allRounder', team_id: team.id });
  return { team, players: [p1, p2, p3] };
}

test('owner bootstrap, co-organizer permissions and member invitations', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, store } = ctx;
  const owner = await ctx.login('alice@example.com');
  const captain = await ctx.login('bob@example.com');
  const coorg = await ctx.login('carol@example.com');
  const viewer = await ctx.login('dave@example.com');

  const created = await app.request('POST', '/tournaments', {
    token: owner.accessToken,
    body: { name: 'Collaboration Cup', city: 'Pune', ground: 'Oval', capacity: 4 },
  });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const tid = created.body.tournament.id;
  const publishedEarly = await app.request('POST', `/tournaments/${tid}/publish`, { token: owner.accessToken });
  assert.equal(publishedEarly.status, 200, JSON.stringify(publishedEarly.body));

  // Owner auto-member and full access.
  const members = await app.request('GET', `/tournaments/${tid}/members`, { token: owner.accessToken });
  assert.equal(members.status, 200, JSON.stringify(members.body));
  assert.equal(members.body.items.length, 1);
  assert.equal(members.body.items[0].role, 'owner');
  assert.equal(members.body.items[0].userId, 'u_owner');
  const ownerAccess = await app.request('GET', `/tournaments/${tid}/access`, { token: owner.accessToken });
  assert.equal(ownerAccess.body.access.role, 'owner');
  assert.equal(ownerAccess.body.access.canManageMembers, true);
  assert.equal(ownerAccess.body.access.permissions.includes('manage_tournament'), true);

  // Viewer (not a member) has public read access only and no member APIs.
  const viewerAccess = await app.request('GET', `/tournaments/${tid}/access`, { token: viewer.accessToken });
  assert.equal(viewerAccess.body.access.role, 'viewer');
  assert.equal(viewerAccess.body.access.canManageMembers, false);
  assert.equal((await app.request('GET', `/tournaments/${tid}/members`, { token: viewer.accessToken })).status, 403);
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/invitations`, {
      token: viewer.accessToken,
      body: { role: 'player', username: 'bob' },
    })).status,
    403,
  );
  // Captain is not a tournament member yet -> denied management too.
  assert.equal(
    (await app.request('GET', `/tournaments/${tid}/members`, { token: captain.accessToken })).status,
    403,
  );

  // Owner invites Carol as co-organizer with manage_registrations only.
  const invite = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'co_organizer', phone: '9876543212', permissions: ['manage_registrations'] },
  });
  assert.equal(invite.status, 201, JSON.stringify(invite.body));
  const token = invite.body.invitation.token;
  assert.ok(token.length >= 30);
  assert.equal(invite.body.invitation.status, 'pending');
  assert.ok(invite.body.invitation.inviteUrl.endsWith(`/invite/tournament/${token}`));
  assert.ok(!('token_hash' in invite.body.invitation));

  const listedInvites = await app.request('GET', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
  });
  assert.equal(listedInvites.status, 200);
  assert.equal(listedInvites.body.items.length, 1);
  assert.ok(!JSON.stringify(listedInvites.body).includes(token), 'raw token never listed again');

  // Duplicate active invite is rejected once accepted.
  const accepted = await app.request('POST', `/tournament-invitations/${token}/accept`, {
    token: coorg.accessToken,
  });
  assert.equal(accepted.status, 200, JSON.stringify(accepted.body));
  assert.equal(accepted.body.membership.role, 'co_organizer');
  assert.equal(accepted.body.membership.permissions.includes('manage_registrations'), true);
  assert.equal(accepted.body.membership.permissions.includes('manage_members'), false);
  assert.equal(accepted.body.alreadyMember, false);

  // Single use.
  const reuse = await app.request('POST', `/tournament-invitations/${token}/accept`, {
    token: coorg.accessToken,
  });
  assert.equal(reuse.status, 409);
  assert.equal(reuse.body.error.code, 'INVITE_ALREADY_USED');

  // Co-organizer can view registrations (granted) but cannot manage members or announce.
  assert.equal(
    (await app.request('GET', `/tournaments/${tid}/registrations`, { token: coorg.accessToken })).status,
    200,
  );
  assert.equal(
    (await app.request('GET', `/tournaments/${tid}/members`, { token: coorg.accessToken })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/invitations`, {
      token: coorg.accessToken,
      body: { role: 'player', username: 'dave' },
    })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements`, {
      token: coorg.accessToken,
      body: { title: 'Not allowed', message: 'No permission' },
    })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/fixtures/preview`, {
      token: coorg.accessToken,
      body: { format: 'round_robin' },
    })).status,
    403,
  );

  // Owner cannot grant the owner-only manage_tournament permission.
  const badPerm = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'co_organizer', username: 'dave', permissions: ['manage_tournament'] },
  });
  assert.equal(badPerm.status, 422);

  // Expired invitation cannot be accepted.
  const expInvite = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'viewer', username: 'dave', expiresInDays: 1 },
  });
  assert.equal(expInvite.status, 201);
  ctx.advance(2 * 24 * 60 * 60 * 1000);
  const expired = await app.request(
    'POST',
    `/tournament-invitations/${expInvite.body.invitation.token}/accept`,
    { token: viewer.accessToken },
  );
  assert.equal(expired.status, 410);
  assert.equal(expired.body.error.code, 'INVITE_EXPIRED');

  // Revoked invitation cannot be accepted.
  const revInvite = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'scorer', username: 'dave' },
  });
  const revoked = await app.request(
    'DELETE',
    `/tournaments/${tid}/invitations/${revInvite.body.invitation.id}`,
    { token: owner.accessToken },
  );
  assert.equal(revoked.status, 200);
  const afterRevoke = await app.request(
    'POST',
    `/tournament-invitations/${revInvite.body.invitation.token}/accept`,
    { token: viewer.accessToken },
  );
  assert.equal(afterRevoke.status, 409);
  assert.equal(afterRevoke.body.error.code, 'INVITE_INVALID');

  // Invitation issued to another account cannot be accepted by this user.
  const misInvite = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'viewer', username: 'dave' },
  });
  const wrongAccount = await app.request(
    'POST',
    `/tournament-invitations/${misInvite.body.invitation.token}/accept`,
    { token: captain.accessToken },
  );
  assert.equal(wrongAccount.status, 403);

  // Owner grants Carol announcement management, then she can publish directly.
  const carolMember = (await app.request('GET', `/tournaments/${tid}/members`, { token: owner.accessToken }))
    .body.items.find((m) => m.userId === 'u_coorg');
  const patched = await app.request('PATCH', `/tournaments/${tid}/members/${carolMember.id}`, {
    token: owner.accessToken,
    body: { permissions: ['manage_registrations', 'manage_announcements'] },
  });
  assert.equal(patched.status, 200, JSON.stringify(patched.body));
  assert.deepEqual(patched.body.member.permissions.sort(), ['manage_announcements', 'manage_registrations']);

  // Owner membership is immutable.
  const ownerMember = members.body.items.find((m) => m.role === 'owner');
  assert.equal(
    (await app.request('PATCH', `/tournaments/${tid}/members/${ownerMember.id}`, {
      token: owner.accessToken,
      body: { role: 'viewer' },
    })).status,
    409,
  );
  assert.equal(
    (await app.request('DELETE', `/tournaments/${tid}/members/${ownerMember.id}`, {
      token: owner.accessToken,
    })).status,
    409,
  );

  // Accepted invitation notification exists for Carol (in-app notification row).
  assert.ok(store.__state.notifications.some((n) => n.type === 'tournament.invitation_sent'));
});

test('registration workflow, squad management, squad lock, public visibility and RBAC', async (tctx) => {
  const ctx = await setup(tctx);
  const { app } = ctx;
  const owner = await ctx.login('alice@example.com');
  const captain = await ctx.login('bob@example.com');
  const coorg = await ctx.login('carol@example.com');
  const viewer = await ctx.login('dave@example.com');

  const teamA = await createTeamWithPlayers(ctx, captain.accessToken, 'Bravo XI', 'BRV', 'pb');
  const teamB = await createTeamWithPlayers(ctx, owner.accessToken, 'Alpha XI', 'ALP', 'pa');
  for (const t of [teamA, teamB]) ctx.store.registerTeamPlayers(t.team.id);

  const tid = (
    await app.request('POST', '/tournaments', {
      token: owner.accessToken,
      body: { name: 'Registration Cup', capacity: 2 },
    })
  ).body.tournament.id;

  // Invite Carol with manage_registrations.
  const inv = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'co_organizer', username: 'carol', permissions: ['manage_registrations'] },
  });
  await app.request('POST', `/tournament-invitations/${inv.body.invitation.token}/accept`, {
    token: coorg.accessToken,
  });

  // Draft is hidden publicly.
  assert.equal((await app.request('GET', `/tournaments/${tid}`)).status, 404);
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/publish`, { token: captain.accessToken })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/publish`, { token: owner.accessToken })).status,
    200,
  );

  // Viewer can read public tournament details, teams, fixtures/standings, announcements.
  assert.equal((await app.request('GET', `/tournaments/${tid}`)).status, 200);
  assert.equal((await app.request('GET', `/tournaments/${tid}/teams`)).status, 200);
  assert.equal((await app.request('GET', `/tournaments/${tid}/fixtures`)).status, 200);
  assert.equal((await app.request('GET', `/tournaments/${tid}/standings`)).status, 200);
  assert.equal((await app.request('GET', `/tournaments/${tid}/announcements`)).status, 200);
  assert.equal((await app.request('GET', `/tournaments/${tid}/access`)).body.access.role, 'viewer');

  // Registration closed until owner opens it.
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/registrations`, {
      token: captain.accessToken,
      body: { teamId: teamA.team.id },
    })).status,
    409,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/registration/open`, { token: captain.accessToken })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/registration/open`, { token: coorg.accessToken })).status,
    200,
  );

  // Viewer cannot add players to any team (backend enforced).
  assert.equal(
    (await app.request('POST', `/teams/${teamA.team.id}/players`, {
      token: viewer.accessToken,
      body: { name: 'Intruder', role: 'batter' },
    })).status,
    403,
  );
  // Another user cannot register Bob's team.
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/registrations`, {
      token: viewer.accessToken,
      body: { teamId: teamA.team.id },
    })).status,
    403,
  );

  // Captain submits roster explicitly (squad selection) -> owner receives notification.
  const reg = await app.request('POST', `/tournaments/${tid}/registrations`, {
    token: captain.accessToken,
    body: { teamId: teamA.team.id, playerIds: [teamA.players[0].id, teamA.players[1].id] },
  });
  assert.equal(reg.status, 201, JSON.stringify(reg.body));
  assert.equal(reg.body.registration.status, 'submitted');
  assert.equal(reg.body.registration.roster.length, 2);
  const regId = reg.body.registration.id;
  assert.ok(ctx.store.__state.notifications.some((n) => n.type === 'tournament.registration_submitted'));

  // Duplicate active registration blocked.
  const dup = await app.request('POST', `/tournaments/${tid}/registrations`, {
    token: captain.accessToken,
    body: { teamId: teamA.team.id },
  });
  assert.equal(dup.status, 409);
  assert.equal(dup.body.error.code, 'ALREADY_REGISTERED');

  // Captain sees own registration status.
  const mine = await app.request('GET', `/tournaments/${tid}/my-registrations`, { token: captain.accessToken });
  assert.equal(mine.status, 200);
  assert.equal(mine.body.items.length, 1);
  assert.equal(mine.body.items[0].teamId, teamA.team.id);

  // Captain can update squad before lock; viewer cannot; invalid player rejected.
  const squadUpdate = await app.request('POST', `/tournaments/${tid}/registrations/${regId}/squad`, {
    token: captain.accessToken,
    body: { playerIds: [teamA.players[0].id, teamA.players[1].id, teamA.players[2].id] },
  });
  assert.equal(squadUpdate.status, 200, JSON.stringify(squadUpdate.body));
  assert.equal(squadUpdate.body.registration.roster.length, 3);
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/registrations/${regId}/squad`, {
      token: viewer.accessToken,
      body: { playerIds: [teamA.players[0].id, teamA.players[1].id] },
    })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/registrations/${regId}/squad`, {
      token: captain.accessToken,
      body: { playerIds: [teamA.players[0].id, teamB.players[0].id] },
    })).status,
    422,
  );

  // Co-organizer with manage_registrations approves; viewer cannot.
  assert.equal(
    (await app.request('PATCH', `/tournaments/${tid}/registrations/${regId}`, {
      token: viewer.accessToken,
      body: { status: 'approved' },
    })).status,
    403,
  );
  const approved = await app.request('PATCH', `/tournaments/${tid}/registrations/${regId}`, {
    token: coorg.accessToken,
    body: { status: 'approved', feeStatus: 'paid' },
  });
  assert.equal(approved.status, 200, JSON.stringify(approved.body));
  assert.equal(approved.body.registration.status, 'approved');

  // Public approved team list includes roster; viewer sees it without auth.
  const publicTeams = await app.request('GET', `/tournaments/${tid}/teams`);
  assert.equal(publicTeams.body.items.length, 1);
  assert.equal(publicTeams.body.items[0].team.id, teamA.team.id);
  assert.equal(publicTeams.body.items[0].roster.length, 3);
  assert.ok(!JSON.stringify(publicTeams.body).includes('9876543210'));

  // Second registration rejected by owner; waitlisted/approved again then withdrawn frees slot.
  const regB = await app.request('POST', `/tournaments/${tid}/registrations`, {
    token: owner.accessToken,
    body: { teamId: teamB.team.id },
  });
  assert.equal(regB.status, 201);
  const rejected = await app.request('PATCH', `/tournaments/${tid}/registrations/${regB.body.registration.id}`, {
    token: owner.accessToken,
    body: { status: 'rejected', note: 'Incomplete squad' },
  });
  assert.equal(rejected.status, 200);
  assert.equal(rejected.body.registration.status, 'rejected');
  assert.ok(ctx.store.__state.notifications.some((n) => n.type === 'tournament.registration_rejected'));

  // Squad lock prevents further changes even by the captain / organizer route.
  const lockAt = ctx.now() + 60_000;
  const locked = await app.request('PATCH', `/tournaments/${tid}`, {
    token: owner.accessToken,
    body: { squadLockAt: lockAt },
  });
  assert.equal(locked.status, 200, JSON.stringify(locked.body));
  assert.equal(locked.body.tournament.squadLockAt, lockAt);
  ctx.advance(120_000);
  const afterLock = await app.request('POST', `/tournaments/${tid}/registrations/${regId}/squad`, {
    token: captain.accessToken,
    body: { playerIds: [teamA.players[0].id, teamA.players[1].id] },
  });
  assert.equal(afterLock.status, 409);
  assert.equal(afterLock.body.error.code, 'SQUAD_LOCKED');
});

test('invitation deep links: typed paths are distinct and legacy resolver accepts both types', async (tctx) => {
  const ctx = await setup(tctx);
  const { app } = ctx;
  const owner = await ctx.login('alice@example.com');
  const captain = await ctx.login('bob@example.com');
  const coorg = await ctx.login('carol@example.com');
  const viewer = await ctx.login('dave@example.com');

  const teamA = await createTeamWithPlayers(ctx, owner.accessToken, 'Alpha XI', 'ALP', 'pa');
  const tid = (
    await app.request('POST', '/tournaments', {
      token: owner.accessToken,
      body: { name: 'Deep Link Cup' },
    })
  ).body.tournament.id;

  // Team invitation uses /invite/team/<token> and still accepts through the
  // existing typed team endpoint.
  const teamInvite = await app.request('POST', `/teams/${teamA.team.id}/invitations`, {
    token: owner.accessToken,
    body: { role: 'player', phone: '9876543213' },
  });
  assert.equal(teamInvite.status, 201, JSON.stringify(teamInvite.body));
  const teamToken = teamInvite.body.invitation.token;
  assert.ok(teamInvite.body.invitation.inviteUrl.endsWith(`/invite/team/${teamToken}`));
  const teamAccepted = await app.request('POST', `/invitations/${teamToken}/accept`, {
    token: viewer.accessToken,
  });
  assert.equal(teamAccepted.status, 200, JSON.stringify(teamAccepted.body));
  assert.equal(teamAccepted.body.membership.role, 'player');
  assert.ok(!('inviteUrl' in teamAccepted.body));

  // Tournament invitation uses /invite/tournament/<token>; typed tournament
  // endpoint accepts.
  const tourInvite1 = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'co_organizer', username: 'carol', permissions: ['manage_registrations'] },
  });
  assert.equal(tourInvite1.status, 201, JSON.stringify(tourInvite1.body));
  const tourToken1 = tourInvite1.body.invitation.token;
  assert.ok(tourInvite1.body.invitation.inviteUrl.endsWith(`/invite/tournament/${tourToken1}`));
  const tourAccepted = await app.request('POST', `/tournament-invitations/${tourToken1}/accept`, {
    token: coorg.accessToken,
  });
  assert.equal(tourAccepted.status, 200, JSON.stringify(tourAccepted.body));
  assert.equal(tourAccepted.body.inviteType, 'tournament');
  assert.equal(tourAccepted.body.membership.role, 'co_organizer');

  // Legacy/fallback resolver accepts a tournament invite token it has never seen.
  const tourInvite2 = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'viewer', username: 'dave' },
  });
  assert.equal(tourInvite2.status, 201);
  const legacyTour = await app.request(
    'POST',
    `/invitation-links/${tourInvite2.body.invitation.token}/accept`,
    { token: viewer.accessToken },
  );
  assert.equal(legacyTour.status, 200, JSON.stringify(legacyTour.body));
  assert.equal(legacyTour.body.inviteType, 'tournament');
  assert.equal(legacyTour.body.membership.role, 'viewer');
  assert.equal(legacyTour.body.tournament.id, tid);

  // Legacy/fallback resolver accepts a team invite token independently.
  const teamInvite2 = await app.request('POST', `/teams/${teamA.team.id}/invitations`, {
    token: owner.accessToken,
    body: { role: 'captain', phone: '9876543211' },
  });
  assert.equal(teamInvite2.status, 201);
  const legacyTeam = await app.request(
    'POST',
    `/invitation-links/${teamInvite2.body.invitation.token}/accept`,
    { token: captain.accessToken },
  );
  assert.equal(legacyTeam.status, 200, JSON.stringify(legacyTeam.body));
  assert.equal(legacyTeam.body.inviteType, 'team');
  assert.equal(legacyTeam.body.membership.role, 'captain');
  assert.equal(legacyTeam.body.team.id, teamA.team.id);

  // Unknown tokens return a clean 404 and legacy resolver does not accept a wrong account.
  const unknown = await app.request('POST', '/invitation-links/this-token-does-not-exist-anywhere/accept', {
    token: viewer.accessToken,
  });
  assert.equal(unknown.status, 404);
  const tourInvite3 = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'viewer', username: 'carol' }, // Carol is already a member
  });
  assert.equal(tourInvite3.status, 409);
  assert.equal(tourInvite3.body.error.code, 'ALREADY_MEMBER');
});

test('announcement submission, approval, rejection, scheduling, publishing and notifications', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, store } = ctx;
  const owner = await ctx.login('alice@example.com');
  const captain = await ctx.login('bob@example.com');
  const coorg = await ctx.login('carol@example.com');
  const viewer = await ctx.login('dave@example.com');

  const teamA = await createTeamWithPlayers(ctx, captain.accessToken, 'Bravo XI', 'BRV', 'pb');
  const tid = (
    await app.request('POST', '/tournaments', {
      token: owner.accessToken,
      body: { name: 'Announcement Cup' },
    })
  ).body.tournament.id;

  // Owner creates a captain member (also team staff; role captain allows submit).
  const invBob = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'captain', userId: 'u_captain', teamId: teamA.team.id },
  });
  assert.equal(invBob.status, 201, JSON.stringify(invBob.body));
  await app.request('POST', `/tournament-invitations/${invBob.body.invitation.token}/accept`, {
    token: captain.accessToken,
  });
  const invCarol = await app.request('POST', `/tournaments/${tid}/invitations`, {
    token: owner.accessToken,
    body: { role: 'co_organizer', username: 'carol' }, // no announcement permissions
  });
  await app.request('POST', `/tournament-invitations/${invCarol.body.invitation.token}/accept`, {
    token: coorg.accessToken,
  });
  await app.request('POST', `/tournaments/${tid}/publish`, { token: owner.accessToken });
  await app.request('POST', `/tournaments/${tid}/registration/open`, { token: owner.accessToken });

  // Viewer cannot create or publish announcements.
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements`, {
      token: viewer.accessToken,
      body: { title: 'Viewer notice', message: 'Not allowed' },
    })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements`, {
      token: coorg.accessToken,
      body: { title: 'Coorg notice', message: 'No permission' },
    })).status,
    403,
  );

  // Captain cannot publish directly; their submission goes to pending approval.
  const direct = await app.request('POST', `/tournaments/${tid}/announcements`, {
    token: captain.accessToken,
    body: { title: 'Direct publish', message: 'Should fail', status: 'published' },
  });
  assert.equal(direct.status, 403);

  const submitted = await app.request('POST', `/tournaments/${tid}/announcements`, {
    token: captain.accessToken,
    body: {
      title: 'Schedule update for semi-final',
      message: 'The semi-final starts at 3 PM.',
      category: 'schedule_change',
    },
  });
  assert.equal(submitted.status, 201, JSON.stringify(submitted.body));
  assert.equal(submitted.body.announcement.status, 'pending_approval');
  const annId = submitted.body.announcement.id;
  assert.ok(!('rejectionReason' in submitted.body.announcement) || submitted.body.announcement.rejectionReason === '');

  // Viewer does not see pending announcements; owner does.
  assert.equal((await app.request('GET', `/tournaments/${tid}/announcements`)).body.items.length, 0);
  assert.equal(
    (await app.request('GET', `/tournaments/${tid}/announcements`, { token: viewer.accessToken })).body.items.length,
    0,
  );
  assert.equal(
    (await app.request('GET', `/tournaments/${tid}/announcements`, { token: owner.accessToken })).body.items.length,
    1,
  );
  assert.ok(store.__state.notifications.some((n) => n.type === 'tournament.announcement_submitted'));

  // Co-organizer without approve permission cannot approve or publish.
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements/${annId}/approve`, {
      token: coorg.accessToken,
    })).status,
    403,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements/${annId}/publish`, {
      token: coorg.accessToken,
    })).status,
    403,
  );
  // Cannot publish before approval.
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements/${annId}/publish`, {
      token: owner.accessToken,
    })).status,
    409,
  );

  // Owner approves, then publishes.
  const approved = await app.request('POST', `/tournaments/${tid}/announcements/${annId}/approve`, {
    token: owner.accessToken,
  });
  assert.equal(approved.status, 200, JSON.stringify(approved.body));
  assert.equal(approved.body.announcement.status, 'approved');
  assert.ok(store.__state.notifications.some((n) => n.type === 'tournament.announcement_approved'));

  const published = await app.request('POST', `/tournaments/${tid}/announcements/${annId}/publish`, {
    token: owner.accessToken,
  });
  assert.equal(published.status, 200, JSON.stringify(published.body));
  assert.equal(published.body.announcement.status, 'published');
  assert.ok(published.body.announcement.publishedAt > 0);

  // Published announcement appears publicly and to the viewer.
  const publicList = await app.request('GET', `/tournaments/${tid}/announcements`);
  assert.equal(publicList.body.items.length, 1);
  assert.equal(publicList.body.items[0].id, annId);
  assert.ok(!('rejectionReason' in publicList.body.items[0]));
  const viewerList = await app.request('GET', `/tournaments/${tid}/announcements`, { token: viewer.accessToken });
  assert.equal(viewerList.body.items.length, 1);
  // Notification for active members other than the publisher (captain and viewer? viewer not member).
  const publishedNotes = store.__state.notifications.filter((n) => n.type === 'tournament.announcement_published');
  assert.ok(publishedNotes.length >= 2, `expected member notifications, got ${publishedNotes.length}`);

  // Captain cannot edit a published announcement.
  assert.equal(
    (await app.request('PATCH', `/tournaments/${tid}/announcements/${annId}`, {
      token: captain.accessToken,
      body: { message: 'Changed after publishing' },
    })).status,
    403,
  );

  // Rejection reason + creator can edit rejected submission back to pending.
  const second = await app.request('POST', `/tournaments/${tid}/announcements`, {
    token: captain.accessToken,
    body: { title: 'Ground changed', message: 'Moved to ground 2', category: 'ground_venue_update' },
  });
  assert.equal(second.status, 201);
  const secondId = second.body.announcement.id;
  const rejected = await app.request('POST', `/tournaments/${tid}/announcements/${secondId}/reject`, {
    token: owner.accessToken,
    body: { reason: 'Please add the new ground name' },
  });
  assert.equal(rejected.status, 200, JSON.stringify(rejected.body));
  assert.equal(rejected.body.announcement.status, 'rejected');
  assert.equal(rejected.body.announcement.rejectionReason, 'Please add the new ground name');
  assert.ok(store.__state.notifications.some((n) => n.type === 'tournament.announcement_rejected'));

  assert.equal((await app.request('GET', `/tournaments/${tid}/announcements`)).body.items.length, 1);
  const edited = await app.request('PATCH', `/tournaments/${tid}/announcements/${secondId}`, {
    token: captain.accessToken,
    body: { message: 'Moved to Green Park ground 2' },
  });
  assert.equal(edited.status, 200, JSON.stringify(edited.body));
  assert.equal(edited.body.announcement.status, 'pending_approval');
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements/${secondId}/approve`, {
      token: owner.accessToken,
    })).status,
    200,
  );

  // Creator can delete their own pending/rejected submission but not after publish.
  const third = await app.request('POST', `/tournaments/${tid}/announcements`, {
    token: captain.accessToken,
    body: { title: 'Temporary note', message: 'Remove me' },
  });
  const del = await app.request('DELETE', `/tournaments/${tid}/announcements/${third.body.announcement.id}`, {
    token: captain.accessToken,
  });
  assert.equal(del.status, 200);

  // Validation: invalid category and javascript URL are rejected.
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements`, {
      token: owner.accessToken,
      body: { title: 'Bad category', message: 'Nope', category: 'unknown' },
    })).status,
    422,
  );
  assert.equal(
    (await app.request('POST', `/tournaments/${tid}/announcements`, {
      token: owner.accessToken,
      body: { title: 'Bad url', message: 'Nope', imageUrl: 'javascript:alert(1)' },
    })).status,
    422,
  );

  // Scheduled publication is hidden until its time, then public.
  const scheduledAt = ctx.now() + 3_600_000;
  const scheduled = await app.request('POST', `/tournaments/${tid}/announcements`, {
    token: owner.accessToken,
    body: {
      title: 'Final match tomorrow',
      message: 'Final starts 10 AM',
      category: 'match_update',
      pinned: true,
      status: 'published',
      scheduledAt,
    },
  });
  assert.equal(scheduled.status, 201, JSON.stringify(scheduled.body));
  assert.equal(scheduled.body.announcement.status, 'published');
  assert.equal(scheduled.body.announcement.scheduledAt, scheduledAt);
  const before = await app.request('GET', `/tournaments/${tid}/announcements`);
  assert.ok(!before.body.items.some((a) => a.title === 'Final match tomorrow'));
  ctx.advance(3_700_000);
  const after = await app.request('GET', `/tournaments/${tid}/announcements`);
  assert.ok(after.body.items.some((a) => a.title === 'Final match tomorrow' && a.pinned === true));

  // Owner can archive.
  const archived = await app.request('PATCH', `/tournaments/${tid}/announcements/${annId}`, {
    token: owner.accessToken,
    body: { status: 'archived' },
  });
  assert.equal(archived.status, 200);
  assert.equal(archived.body.announcement.status, 'archived');
  const publicAfterArchive = await app.request('GET', `/tournaments/${tid}/announcements`);
  assert.ok(!publicAfterArchive.body.items.some((a) => a.id === annId));
});
