import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { computeStandings } from '../../src/v1/fixtures.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const TEAMS = [
  { id: 'a', name: 'Alpha' },
  { id: 'b', name: 'Bravo' },
];
const RULES = { points_win: 3, points_tie: 1, points_no_result: 1, points_loss: 1, bonus_enabled: true, bonus_points: 1 };

/** [points of A, points of B] after one league match. */
function pair(match, rules = RULES) {
  const rows = computeStandings({
    teams: TEAMS,
    fixtures: [{ id: 'f', team_a_id: 'a', team_b_id: 'b', status: 'completed', ...match }],
    rules,
  });
  for (const row of rows) {
    assert.equal(row.points, row.basePoints + row.bonusPoints);
    assert.equal(row.points, row.matches.reduce((sum, m) => sum + m.base + m.bonus, 0));
  }
  return ['a', 'b'].map((id) => rows.find((row) => row.teamId === id).points);
}

test('a loss gives its points, whichever side lost', () => {
  assert.deepEqual(pair({ winner_team_id: 'a' }), [3, 1]);
  assert.deepEqual(pair({ winner_team_id: 'b' }), [1, 3]);
  assert.deepEqual(pair({ winner_team_id: 'b' }, { pointsWin: 3, pointsLoss: 1 }), [1, 3], 'names as the app writes them');
  assert.deepEqual(pair({ winner_team_id: 'a' }, { points_win: 0, points_loss: 0 }), [0, 0]);
  assert.deepEqual(pair({ winner_team_id: 'a' }, {}), [2, 0], 'the defaults stay 2 and 0');
});

test('only an outright win of a chosen match gives the bonus', () => {
  const bonus = { bonus_eligible: true };
  assert.deepEqual(pair({ winner_team_id: 'a', ...bonus }), [4, 1]);
  assert.deepEqual(pair({ winner_team_id: 'b', ...bonus }), [1, 4], 'a corrected result moves the bonus');
  assert.deepEqual(pair({ winner_team_id: 'b' }), [1, 3]);
  assert.deepEqual(pair(bonus), [1, 1], 'tie');
  assert.deepEqual(pair({ ...bonus, status: 'abandoned' }), [1, 1]);
  assert.deepEqual(pair({ ...bonus, status: 'cancelled', winner_team_id: 'a' }), [0, 0]);
  assert.deepEqual(pair({ winner_team_id: 'a', ...bonus }, { ...RULES, bonus_enabled: false }), [3, 1]);
  assert.deepEqual(pair({ winner_team_id: 'a', ...bonus }, { ...RULES, bonus_points: 0 }), [3, 1]);
});

test('the bonus ranks teams but leaves the run rate and other teams alone', () => {
  const teams = [...TEAMS, { id: 'c', name: 'Charlie' }, { id: 'd', name: 'Delta' }];
  const fixtures = [
    { id: 'f1', team_a_id: 'a', team_b_id: 'b', status: 'completed', winner_team_id: 'a' },
    { id: 'f2', team_a_id: 'c', team_b_id: 'd', status: 'completed', winner_team_id: 'd', bonus_eligible: true },
  ];
  const on = computeStandings({ teams, fixtures, rules: RULES });
  const off = computeStandings({ teams, fixtures, rules: { ...RULES, bonus_enabled: false } });
  assert.deepEqual(on.map((r) => [r.teamId, r.points]), [['d', 4], ['a', 3], ['b', 1], ['c', 1]]);
  assert.deepEqual(off.map((r) => r.teamId), ['a', 'd', 'b', 'c']);
  const rate = (rows) => Object.fromEntries(rows.map((r) => [r.teamId, r.nrr]));
  assert.deepEqual(rate(on), rate(off));
});

const PASSWORD = 'correct horse battery staple';
const HASH = bcrypt.hashSync(PASSWORD, 4);

async function setup(t) {
  const store = createMemoryStore();
  const app = await startTestApp({ store, now: () => 1_800_000_000_000 });
  t.after(() => app.close());
  const tokens = {};
  const call = async (user, method, path, body) => {
    if (user && !tokens[user]) {
      store.seedUser({ id: `u_${user}`, name: user, username: user, email: `${user}@example.com`, password_hash: HASH });
      tokens[user] = (await app.request('POST', '/auth/login', { body: { email: `${user}@example.com`, password: PASSWORD } })).body.accessToken;
    }
    return app.request(method, path, { token: user ? tokens[user] : undefined, body });
  };
  const cup = `/tournaments/${(await call('org', 'POST', '/tournaments', { name: 'Points Cup' })).body.tournament.id}`;
  await call('org', 'POST', `${cup}/publish`);
  const id = cup.split('/').pop();
  const teams = [];
  for (const name of ['Alpha', 'Bravo']) teams.push((await call('org', 'POST', '/teams', { name })).body.team.id);
  const draw = async (format, slot) => {
    await store.createTournamentStage({ id: `st_${slot}`, tournament_id: id, name: format, format, created_at: 1 });
    await store.createFixture({ id: `fx_${slot}`, tournament_id: id, stage_id: `st_${slot}`, slot, team_a_id: teams[0], team_b_id: teams[1], status: 'scheduled', created_at: 1 });
    return `${cup}/fixtures/fx_${slot}`;
  };
  const points = async () => {
    const { rows } = (await call(null, 'GET', `${cup}/standings`)).body;
    return teams.map((team) => rows.find((row) => row.teamId === team)?.points ?? 0);
  };
  return { store, call, cup, teams, draw, points };
}

test('rules: version, lock after the first result, preview and audit', async (t) => {
  const { store, call, cup, teams, draw, points } = await setup(t);
  const save = (body, user = 'org') => call(user, 'PATCH', `${cup}/rules`, body);
  const league = await draw('round_robin', 1);
  const next = await draw('manual', 2);
  const final = await draw('knockout', 3);

  assert.equal((await save({ pointsWin: 3 })).status, 422, 'the version is needed');
  assert.equal((await save({ bonusPoints: 11, expectedVersion: 0 })).status, 422);
  assert.equal((await save({ bonusPoints: 1.5, expectedVersion: 0 })).status, 422);
  assert.equal((await save({ bonusEnabled: 'yes', expectedVersion: 0 })).status, 422);
  assert.equal((await save({ pointsWin: 3, expectedVersion: 0 }, 'guest')).status, 403);
  const first = await save({ pointsWin: 3, pointsLoss: 1, bonusEnabled: true, expectedVersion: 0 });
  assert.equal(first.status, 200, JSON.stringify(first.body));
  assert.deepEqual([first.body.rules.version, first.body.rules.bonusPoints, first.body.locked], [1, 1, false]);
  const late = await save({ pointsWin: 5, expectedVersion: 0 });
  assert.deepEqual([late.status, late.body.error.code], [409, 'RULES_CHANGED']);

  const flag = (path, bonusEligible = true, user = 'org') => call(user, 'PATCH', path, { bonusEligible });
  assert.equal((await flag(league, true, 'guest')).status, 403);
  assert.equal((await flag(league, 'yes')).status, 422);
  assert.equal((await flag(league)).body.fixture.bonusEligible, true);
  assert.equal((await flag(final)).body.error.code, 'BONUS_NOT_ALLOWED');

  const result = (path, body) => call('org', 'POST', `${path}/result`, body);
  const won = (team) => ({ status: 'completed', winnerTeamId: teams[team] });
  await result(league, won(0));
  assert.deepEqual(await points(), [4, 1]);
  await result(league, won(0));
  assert.deepEqual(await points(), [4, 1], 'the same result again adds nothing');
  await result(league, won(1));
  assert.deepEqual(await points(), [1, 4]);
  await result(final, won(0));
  assert.deepEqual(await points(), [1, 4], 'a knockout gives no league points');
  assert.equal((await flag(league, false)).body.error.code, 'MATCH_STARTED');
  assert.equal((await flag(next)).status, 200, 'a match that has not started can still be chosen');

  const draft = { pointsWin: 2, bonusPoints: 3 };
  const view = await call('org', 'POST', `${cup}/rules/preview`, draft);
  assert.equal(view.body.locked, true);
  const bravo = view.body.rows.find((row) => row.teamId === teams[1]);
  assert.deepEqual([bravo.oldPoints, bravo.points], [4, 5]);
  assert.deepEqual(await points(), [1, 4], 'a preview saves nothing');
  assert.equal((await call('guest', 'POST', `${cup}/rules/preview`, draft)).status, 403);

  assert.equal((await save({ ...draft, expectedVersion: 1 })).body.error.code, 'RULES_LOCKED');
  assert.equal((await save({ ...draft, expectedVersion: 1, recalculate: true })).status, 422, 'a reason is needed');
  const again = await save({ ...draft, expectedVersion: 1, recalculate: true, reason: 'Agreed with captains' });
  assert.equal(again.body.rules.version, 2);
  assert.deepEqual(await points(), [1, 5]);
  const entry = store.__state.audits.find((row) => row.action === 'tournament.rules_recalculated');
  assert.equal(JSON.stringify(entry).includes('Agreed with captains'), true);

  const shown = (await call(null, 'GET', `${cup}/standings`)).body.rows.find((row) => row.teamId === teams[1]);
  assert.deepEqual([shown.basePoints, shown.bonusPoints], [2, 3]);
  assert.deepEqual(shown.matches, [{ fixtureId: 'fx_1', opponentName: 'Alpha', result: 'won', base: 2, bonus: 3 }]);
});

test('reopening a scored match takes its points back until it ends again', async (t) => {
  const { store, call, cup, teams, draw, points } = await setup(t);
  await call('org', 'PATCH', `${cup}/rules`, { bonusEnabled: true, expectedVersion: 0 });
  const path = await draw('round_robin', 1);
  await call('org', 'PATCH', path, { bonusEligible: true });
  const ended = { status: 'completed', winnerTeamId: teams[0] };
  await store.updateFixture('fx_1', ended);
  assert.deepEqual(await points(), [3, 0]);
  await store.updateFixture('fx_1', { status: 'live', winnerTeamId: null });
  assert.deepEqual(await points(), [0, 0]);
  await store.updateFixture('fx_1', ended);
  assert.deepEqual(await points(), [3, 0]);
});
