/**
 * Adds three ready demo teams to a tournament, for testing only:
 *
 *   node src/demoTeams.js "Demo Cup"
 *
 * Keep the backend running in another window. The script uses the app's own
 * API with the test numbers (+91 10000 00011 to 00033), so it works only while
 * TEST_LOGIN_CODE is set and never on a live server. Running it again does not
 * create anything twice. The organiser still approves the entries in the app.
 */
import './env.js';

const BASE = `http://localhost:${process.env.PORT || 5000}/api/v1`;
const TEAMS = [
  { name: 'Demo Tigers', shortName: 'TIG', first: 11, players: ['Rohan', 'Vikas', 'Imran'] },
  { name: 'Demo Lions', shortName: 'LIO', first: 21, players: ['Suresh', 'Kunal', 'Aditya'] },
  { name: 'Demo Eagles', shortName: 'EAG', first: 31, players: ['Farhan', 'Nitin', 'Joseph'] },
];

async function call(method, path, token, body) {
  let res;
  try {
    res = await fetch(BASE + path, {
      method,
      headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
      body: body ? JSON.stringify(body) : undefined,
    });
  } catch {
    throw new Error('The backend is not running. Start it with "npm start" in another window first.');
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw Object.assign(new Error(data.error?.message || `Request failed (${res.status})`), { code: data.error?.code });
  }
  return data;
}

async function login(number, name) {
  const phone = `+911000000${String(number).padStart(3, '0')}`;
  const { challengeId } = await call('POST', '/auth/otp/send', null, { phone });
  const session = await call('POST', '/auth/otp/verify', null, { challengeId, code: process.env.TEST_LOGIN_CODE });
  if (!session.user?.onboardingCompleted) {
    const username = `demo_${name.toLowerCase()}_${number}`;
    await call('POST', '/auth/onboarding', session.accessToken, { name, username, email: `${username}@example.com` });
  }
  return session.accessToken;
}

async function addTeam(tournament, plan) {
  const captain = await login(plan.first, plan.players[0]);
  const mine = (await call('GET', '/me/teams', captain)).items || [];
  let team = mine.find((t) => t.name === plan.name);
  if (!team) {
    team = (await call('POST', '/teams', captain, { name: plan.name, shortName: plan.shortName })).team;
    for (const name of plan.players) await call('POST', `/teams/${team.id}/players`, captain, { name });
  }
  const base = `/tournaments/${tournament.id}/registrations`;
  let entry;
  try {
    entry = (await call('POST', base, captain, { teamId: team.id })).registration;
  } catch (error) {
    if (error.code !== 'ALREADY_REGISTERED') throw error;
    const entries = (await call('GET', `/tournaments/${tournament.id}/my-registrations`, captain)).items;
    entry = entries.find((e) => e.teamId === team.id && ['submitted', 'approved', 'waitlisted'].includes(e.status));
  }
  const open = entry.roster.filter((p) => !p.registered);
  const own = open.find((p) => p.name === plan.players[0]);
  if (own) await call('POST', `${base}/${entry.id}/players/${own.playerId}/claim`, captain);
  if (open.some((p) => p !== own)) {
    const { items } = await call('POST', `${base}/${entry.id}/player-links`, captain, {});
    for (const link of items) {
      const token = await login(plan.first + plan.players.indexOf(link.name), link.name);
      await call('POST', `/invitations/${link.inviteUrl.split('/').pop()}/accept`, token);
    }
  }
  console.log(`  ${plan.name}: ready (captain 10000 000${plan.first})`);
}

async function main() {
  const name = process.argv[2];
  if (!name) throw new Error('Write the tournament name, for example: node src/demoTeams.js "Demo Cup"');
  if (!/^\d{6}$/.test(process.env.TEST_LOGIN_CODE || '')) throw new Error('TEST_LOGIN_CODE is not set in backend/.env');
  const { items } = await call('GET', '/tournaments?limit=50');
  const tournament = items.find((t) => t.name.toLowerCase() === name.toLowerCase());
  if (!tournament) throw new Error(`No published tournament named "${name}" was found.`);
  console.log(`Adding demo teams to ${tournament.name}. This takes 2 to 3 minutes...`);
  for (const plan of TEAMS) await addTeam(tournament, plan);
  console.log('Done. Now approve the three teams in the app: Your tournaments, Registrations tab.');
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
