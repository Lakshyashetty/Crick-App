import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const HASH = bcrypt.hashSync(PASSWORD, 4);
const settle = () => new Promise((resolve) => setTimeout(resolve, 30));

async function setup(t) {
  const store = createMemoryStore();
  const pushes = [];
  const app = await startTestApp({
    store,
    now: () => 1_800_000_000_000,
    onPointsChanged: (ids) => pushes.push([...ids].sort()),
  });
  t.after(() => app.close());
  const tokens = {};
  const call = async (user, method, path, body) => {
    if (user && !tokens[user]) {
      store.seedUser({ id: `u_${user}`, name: user, username: user, email: `${user}@example.com`, password_hash: HASH });
      tokens[user] = (await app.request('POST', '/auth/login', { body: { email: `${user}@example.com`, password: PASSWORD } })).body.accessToken;
    }
    return app.request(method, path, { token: user ? tokens[user] : undefined, body });
  };
  const created = (await call('org', 'POST', '/tournaments', { name: 'Overlay Cup' })).body.tournament;
  const cup = `/tournaments/${created.id}`;
  const teams = [];
  for (const name of ['Alpha', 'Bravo']) teams.push((await call('org', 'POST', '/teams', { name })).body.team.id);
  await store.createTournamentStage({ id: 'st_1', tournament_id: created.id, name: 'League', format: 'round_robin', created_at: 1 });
  // fx_1 is scored in the app as match m_live; fx_2 has its result typed in by the organiser.
  await store.createFixture({ id: 'fx_1', tournament_id: created.id, stage_id: 'st_1', slot: 1, team_a_id: teams[0], team_b_id: teams[1], status: 'scheduled', match_id: 'm_live', created_at: 1 });
  await store.createFixture({ id: 'fx_2', tournament_id: created.id, stage_id: 'st_1', slot: 2, team_a_id: teams[0], team_b_id: teams[1], status: 'scheduled', created_at: 1 });
  const table = async (matchId = 'm_live') => (await call(null, 'GET', `/matches/${matchId}/points-table`)).body;
  return { app, store, call, cup, id: created.id, teams, pushes, table };
}

test('the overlay gets the real points table of its match, without signing in', async (t) => {
  const { call, cup, id, teams, table } = await setup(t);
  assert.deepEqual((await table()).rows, [], 'a draft tournament shows no table');

  await call('org', 'POST', `${cup}/publish`);
  const before = await table();
  assert.equal(before.tournamentId, id);
  assert.equal(before.tournamentName, 'Overlay Cup');
  assert.deepEqual(before.rows.map((r) => [r.teamName, r.played, r.points]), [['Alpha', 0, 0], ['Bravo', 0, 0]]);

  const saved = await call('org', 'POST', `${cup}/fixtures/fx_2/result`, { status: 'completed', winnerTeamId: teams[1] });
  assert.equal(saved.status, 200, JSON.stringify(saved.body));
  const after = await table();
  const bravo = after.rows.find((r) => r.teamId === teams[1]);
  assert.deepEqual([bravo.position, bravo.played, bravo.won, bravo.points], [1, 1, 1, 2]);
  assert.equal(typeof bravo.nrrText, 'string');
  assert.equal('matches' in bravo, false, 'only what the overlay shows');

  assert.deepEqual((await table('m_friendly')).rows, [], 'a match outside a tournament shows no table');
});

test('saved organiser changes tell the open overlays; previews and refusals do not', async (t) => {
  const { call, cup, teams, pushes, table } = await setup(t);
  await call('org', 'POST', `${cup}/publish`);
  await settle();
  pushes.length = 0;

  await call('org', 'POST', `${cup}/rules/preview`, { pointsWin: 4 });
  assert.equal((await call('guest', 'PATCH', `${cup}/rules`, { pointsWin: 4, expectedVersion: 0 })).status, 403);
  await settle();
  assert.deepEqual(pushes, [], 'nothing was saved');

  assert.equal((await call('org', 'PATCH', `${cup}/rules`, { pointsWin: 4, expectedVersion: 0 })).status, 200);
  await settle();
  assert.deepEqual(pushes, [['m_live']], 'a rules change');

  await call('org', 'POST', `${cup}/fixtures/fx_2/result`, { status: 'completed', winnerTeamId: teams[0] });
  await settle();
  assert.deepEqual(pushes, [['m_live'], ['m_live']], 'a typed-in result');
  assert.equal((await table()).rows.find((r) => r.teamId === teams[0]).points, 4, 'the new rule is in the table');
});

test('a scored match that ends, or leaves its fixture, tells the overlays', async (t) => {
  const { app, store, call, cup, pushes } = await setup(t);
  await call('org', 'POST', `${cup}/publish`);
  await settle();
  pushes.length = 0;

  await app.fixtureHooks.pointsChanged('m_live');
  assert.deepEqual(pushes, [['m_live']]);
  await app.fixtureHooks.pointsChanged('m_friendly');
  assert.deepEqual(pushes, [['m_live']], 'a match outside a tournament tells nobody');

  await store.createMatchForFixture({ id: 'm_live', team_a_id: 'x', team_b_id: 'y', overs: 20, status: 'abandoned', tournament_id: 'any', fixture_id: 'fx_1', created_at: 1 });
  await app.fixtureHooks.changed('m_live');
  assert.equal((await store.getFixture('fx_1')).status, 'abandoned');
  assert.deepEqual(pushes, [['m_live'], ['m_live']], 'a match that ends in the app');

  await app.fixtureHooks.removed('m_live');
  assert.equal((await store.getFixture('fx_1')).match_id ?? null, null);
  assert.deepEqual(pushes, [['m_live'], ['m_live']], 'with no scored match left there is no overlay to tell');
});
