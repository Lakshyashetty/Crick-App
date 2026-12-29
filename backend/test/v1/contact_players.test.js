import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import bcrypt from 'bcryptjs';

const PASSWORD = 'correct horse battery staple';
const HASH = bcrypt.hashSync(PASSWORD, 4);
const PLAYER_ID = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
const PHONES = { asha: '+919800000001', bala: '+919800000002' };

async function setup(t) {
  const store = createMemoryStore();
  const app = await startTestApp({ store, now: () => 1_800_000_000_000 });
  t.after(() => app.close());
  const tokens = {};
  const call = async (user, method, path, body) => {
    if (!tokens[user]) {
      store.seedUser({ id: `u_${user}`, name: user, username: user, email: `${user}@example.com`, phone_e164: PHONES[user] ?? null, password_hash: HASH });
      tokens[user] = (await app.request('POST', '/auth/login', { body: { email: `${user}@example.com`, password: PASSWORD } })).body.accessToken;
    }
    return app.request(method, path, { token: tokens[user], body });
  };
  const team = (await call('cap', 'POST', '/teams', { name: 'Tigers' })).body.team.id;
  const add = (body) => call('cap', 'POST', `/teams/${team}/players`, body);
  const link = (body, by = 'cap') => call(by, 'POST', `/teams/${team}/invitations`, body);
  const join = (user, reply) => call(user, 'POST', `/invitations/${reply.body.invitation.token}/accept`);
  const squad = async () => (await call('cap', 'GET', `/teams/${team}`)).body.team.players.map((p) => p.name).sort();
  return { store, call, team, add, link, join, squad };
}

test('sending the same player again adds nobody twice', async (t) => {
  const { add, squad } = await setup(t);
  const first = await add({ id: PLAYER_ID, name: 'Asha', role: 'bowler' });
  const again = await add({ id: PLAYER_ID, name: 'Asha', role: 'bowler' });
  assert.deepEqual([first.status, first.body.created], [201, true]);
  assert.deepEqual([again.status, again.body.created], [200, false]);
  assert.deepEqual(await squad(), ['Asha']);
});

test('a link locked to a number fills the place of that player, once', async (t) => {
  const { store, call, team, add, link, join, squad } = await setup(t);
  await add({ id: PLAYER_ID, name: 'Asha' });
  const old = await link({ playerId: PLAYER_ID, phone: '98000 00001' });
  const now = await link({ playerId: PLAYER_ID, phone: '098000 00001' });
  assert.equal(now.body.invitation.phoneMasked.includes('98000000'), false, 'the number is not sent back');

  assert.equal((await join('asha', old)).status, 409, 'only the newest link works');
  const wrong = await join('bala', now);
  assert.deepEqual([wrong.status, wrong.body.error.code], [403, 'INVITE_OTHER_PHONE']);
  assert.equal((await join('asha', now)).status, 200);
  assert.equal((await join('asha', now)).status, 409);
  assert.deepEqual(await squad(), ['Asha'], 'no second Asha');
  assert.equal(store.__state.teamMemberships.find((m) => m.user_id === 'u_asha').player_id, PLAYER_ID);
  assert.equal((await link({ playerId: PLAYER_ID })).body.error.code, 'PLAYER_LINKED');

  const page = JSON.stringify((await call('bala', 'GET', `/teams/${team}`)).body);
  assert.equal(page.includes('9800000001'), false, 'public team page has no number');
});

test('player links are for staff, for players of this team', async (t) => {
  const { call, add, link, join } = await setup(t);
  await add({ id: PLAYER_ID, name: 'Asha' });
  assert.equal((await link({ playerId: PLAYER_ID }, 'bala')).status, 403);
  const other = (await call('bala', 'POST', '/teams', { name: 'Lions' })).body.team.id;
  assert.equal((await call('bala', 'POST', `/teams/${other}/invitations`, { playerId: PLAYER_ID })).status, 404);
  assert.equal((await link({ playerId: PLAYER_ID, role: 'captain' })).status, 422);
  assert.equal((await link({ playerId: PLAYER_ID, phone: '12' })).status, 422);
  // Without a number any one person can use the link.
  assert.equal((await join('bala', await link({ playerId: PLAYER_ID }))).status, 200);
});

test('a team enters exactly the chosen players', async (t) => {
  const { call, team, add } = await setup(t);
  const ids = [];
  for (let i = 1; i <= 31; i += 1) ids.push((await add({ name: `P${i}` })).body.player.id);
  const cup = (await call('org', 'POST', '/tournaments', { name: 'City Cup' })).body.tournament.id;
  await call('org', 'POST', `/tournaments/${cup}/publish`);
  await call('org', 'POST', `/tournaments/${cup}/registration/open`);
  const enter = (playerIds) => call('cap', 'POST', `/tournaments/${cup}/registrations`, { teamId: team, playerIds });
  assert.equal((await enter([])).status, 422, 'nobody chosen is not everybody');
  assert.equal((await enter(ids.slice(0, 1))).status, 422);
  assert.equal((await enter(ids)).status, 422, '31 players are too many');
  const entry = await enter(ids.slice(1));
  assert.equal(entry.status, 201);
  assert.equal(entry.body.registration.roster.length, 30);
});
