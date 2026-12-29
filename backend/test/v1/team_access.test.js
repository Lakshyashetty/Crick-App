import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);
const TEAM_ID = '0f8fad5b-d9cb-469f-a165-70867728950e';
const PLAYER_ID = '7c9e6679-7425-40de-944b-e07fc1f90ae7';

async function setup(t) {
  const store = createMemoryStore();
  const app = await startTestApp({ store, now: () => 1_800_000_000_000 });
  t.after(() => app.close());
  const tokens = {};
  const call = async (user, method, path, body) => {
    if (user && !tokens[user]) {
      store.seedUser({ id: `u_${user}`, name: user, username: user, email: `${user}@example.com`, password_hash: PASSWORD_HASH });
      const res = await app.request('POST', '/auth/login', { body: { email: `${user}@example.com`, password: PASSWORD } });
      tokens[user] = res.body.accessToken;
    }
    return app.request(method, path, { token: user ? tokens[user] : undefined, body });
  };
  const team = async (owner, name, count = 2) => {
    const { id } = (await call(owner, 'POST', '/teams', { name })).body.team;
    const players = [];
    for (let i = 1; i <= count; i += 1) {
      players.push((await call(owner, 'POST', `/teams/${id}/players`, { name: `${name} ${i}` })).body.player);
    }
    return { id, players };
  };
  const invite = async (by, id, role) =>
    (await call(by, 'POST', `/teams/${id}/invitations`, { role })).body.invitation.token;
  const join = async (user, token) => call(user, 'POST', `/invitations/${token}/accept`);
  const cup = async (name = 'City Cup') => {
    const { id } = (await call('org', 'POST', '/tournaments', { name })).body.tournament;
    await call('org', 'POST', `/tournaments/${id}/publish`);
    await call('org', 'POST', `/tournaments/${id}/registration/open`);
    return id;
  };
  return { store, call, team, invite, join, cup };
}

test('only the owner, captain and manager change a team and its players', async (t) => {
  const c = await setup(t);
  // The app chooses the ids, so repeating a request is safe.
  const body = { id: TEAM_ID, name: 'Tigers', shortName: 'T' };
  assert.equal((await c.call('owner', 'POST', '/teams', body)).status, 201);
  assert.equal((await c.call('owner', 'POST', '/teams', body)).status, 200);
  assert.equal((await c.call('other', 'POST', '/teams', body)).body.error.code, 'ID_IN_USE');
  assert.equal((await c.call('owner', 'POST', '/teams', { ...body, id: 'x' })).status, 422);
  assert.equal(c.store.__state.teams.filter((x) => x.id === TEAM_ID).length, 1);

  const added = await c.call('owner', 'POST', `/teams/${TEAM_ID}/players`, { id: PLAYER_ID, name: 'Asha', role: 'allRounder' });
  assert.equal(added.body.player.role, 'allRounder', 'the app reads the role by this exact name');

  assert.equal((await c.join('cap', await c.invite('owner', TEAM_ID, 'captain'))).status, 200);
  assert.equal((await c.join('mate', await c.invite('owner', TEAM_ID, 'player'))).status, 200);
  const path = `/teams/${TEAM_ID}/players/${PLAYER_ID}`;
  for (const user of ['mate', 'other']) {
    assert.equal((await c.call(user, 'PATCH', `/teams/${TEAM_ID}`, { name: 'Hacked' })).status, 403);
    assert.equal((await c.call(user, 'POST', `/teams/${TEAM_ID}/players`, { name: 'Hacker' })).status, 403);
    assert.equal((await c.call(user, 'PATCH', path, { name: 'Hacked' })).status, 403);
    assert.equal((await c.call(user, 'DELETE', path)).status, 403);
  }
  assert.equal((await c.call(null, 'DELETE', path)).status, 401);
  assert.equal((await c.call('cap', 'PATCH', path, { name: 'Asha K' })).body.player.name, 'Asha K');
  assert.equal((await c.call('cap', 'DELETE', path)).status, 200);
  assert.equal((await c.call('cap', 'DELETE', path)).status, 404);
  assert.equal((await c.call('cap', 'DELETE', `/teams/${TEAM_ID}`)).status, 403, 'only the owner deletes a team');
  assert.equal((await c.call('owner', 'DELETE', `/teams/${TEAM_ID}`)).status, 200);
});

test('joining as a player adds the person to the squad and members can leave', async (t) => {
  const c = await setup(t);
  const { id } = await c.team('owner', 'Tigers');
  await c.join('mate', await c.invite('owner', id, 'player'));
  const squad = (await c.call(null, 'GET', `/teams/${id}`)).body.team.players;
  assert.deepEqual(squad.map((p) => p.name).sort(), ['Tigers 1', 'Tigers 2', 'mate']);

  assert.equal((await c.call('mate', 'GET', `/teams/${id}/members`)).body.items.length, 2);
  assert.equal((await c.call('other', 'GET', `/teams/${id}/members`)).status, 403);

  assert.equal((await c.call('owner', 'POST', `/teams/${id}/leave`)).body.error.code, 'OWNER_CANNOT_LEAVE');
  assert.equal((await c.call('other', 'POST', `/teams/${id}/leave`)).status, 404);
  assert.equal((await c.call('mate', 'POST', `/teams/${id}/leave`)).status, 200);
  assert.equal((await c.call('mate', 'GET', '/me/teams')).body.items.length, 0);
  const told = c.store.__state.notifications.filter((n) => n.user_id === 'u_owner' && n.type === 'team.member_left');
  assert.deepEqual(told.map((n) => n.message), ['mate has left Tigers.']);
  // They may come back with a new invitation.
  assert.equal((await c.join('mate', await c.invite('owner', id, 'player'))).status, 200);
});

test('one person plays for one team in a tournament', async (t) => {
  const c = await setup(t);
  const cup = await c.cup();
  const tigers = await c.team('cap1', 'Tigers');
  const lions = await c.team('cap2', 'Lions');
  await c.join('raj', await c.invite('cap1', tigers.id, 'player'));
  await c.join('raj', await c.invite('cap2', lions.id, 'player'));
  const first = await c.call('cap1', 'POST', `/tournaments/${cup}/registrations`, { teamId: tigers.id });
  assert.equal(first.status, 201, 'being in two teams is fine until both enter the same tournament');

  const second = await c.call('cap2', 'POST', `/tournaments/${cup}/registrations`, { teamId: lions.id });
  assert.equal(second.body.error.code, 'PLAYER_IN_OTHER_TEAM');
  assert.equal(second.body.error.message, 'raj already plays for Tigers in this tournament. A player can be in one team only.');

  // Without raj the team may enter, but he cannot be added to that squad later.
  const playerIds = lions.players.map((p) => p.id);
  const entry = await c.call('cap2', 'POST', `/tournaments/${cup}/registrations`, { teamId: lions.id, playerIds });
  assert.equal(entry.status, 201);
  const own = c.store.__state.players.find((p) => p.team_id === lions.id && p.name === 'raj').id;
  const path = `/tournaments/${cup}/registrations/${entry.body.registration.id}`;
  assert.equal((await c.call('cap2', 'POST', `${path}/squad`, { playerIds: [...playerIds, own] })).body.error.code, 'PLAYER_IN_OTHER_TEAM');
  assert.equal((await c.call('cap2', 'DELETE', `/teams/${lions.id}/players/${playerIds[0]}`)).body.error.code, 'PLAYER_IN_SQUAD');

  // The same holds for a personal registration link; another cup is free.
  const link = (await c.call('cap2', 'POST', `${path}/player-links`, {})).body.items[0];
  await c.call('cap1', 'POST', `/tournaments/${cup}/registrations/${first.body.registration.id}/players/${tigers.players[0].id}/claim`);
  const taken = await c.join('cap1', link.inviteUrl.split('/').pop());
  assert.equal(taken.body.error.message, 'You already play for Tigers in City Cup. A player can be in one team only.');
  const other = await c.cup('Winter Cup');
  assert.equal((await c.call('cap2', 'POST', `/tournaments/${other}/registrations`, { teamId: lions.id })).status, 201);
});
