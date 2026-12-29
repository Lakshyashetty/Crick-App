import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { youtubeVideoId } from '../../src/v1/matchStreamRoutes.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const HASH = bcrypt.hashSync(PASSWORD, 4);

test('only links to one YouTube video are accepted', () => {
  for (const link of [
    'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10s&si=abc',
    'https://youtube.com/live/dQw4w9WgXcQ?feature=share',
    'https://m.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123',
    ' https://youtu.be/dQw4w9WgXcQ?si=x ',
  ]) assert.equal(youtubeVideoId(link), 'dQw4w9WgXcQ', link);
  for (const link of [
    '',
    'dQw4w9WgXcQ',
    'http://youtu.be/dQw4w9WgXcQ',
    'https://youtube.com.evil.com/watch?v=dQw4w9WgXcQ',
    'https://evil.com/?u=https://youtu.be/dQw4w9WgXcQ',
    'https://user@youtu.be/dQw4w9WgXcQ',
    'https://www.youtube.com/playlist?list=PL123',
    'https://www.youtube.com/@actiscore/live',
    'https://www.youtube.com/live',
    'https://youtu.be/short',
    'https://youtu.be/dQw4w9WgXcQ/extra',
    'https://www.youtube.com/watch?v=dQw4w9WgXcQ"><script>',
  ]) assert.equal(youtubeVideoId(link), null, link);
});

async function setup(t) {
  const store = createMemoryStore();
  for (const id of ['org', 'raj', 'solo']) {
    store.seedUser({ id: `u_${id}`, name: id, username: id, email: `${id}@example.com`, password_hash: HASH });
  }
  store.seedTournament({ id: 'cup', owner_user_id: 'u_org', created_by: 'u_org' });
  store.__state.tournamentMembers.push({ id: 'm1', tournament_id: 'cup', user_id: 'u_raj', role: 'scorer', status: 'active' });
  store.seedMatch({ id: 'a', status: 'live', tournament_id: 'cup', created_by: 'u_raj' });
  store.seedMatch({ id: 'b', status: 'live', created_by: 'u_solo' });
  const clock = { at: 1_800_000_000_000 };
  const app = await startTestApp({ store, now: () => clock.at });
  t.after(() => app.close());
  const tokens = {};
  for (const id of ['org', 'raj', 'solo']) {
    tokens[id] = (await app.request('POST', '/auth/login', { body: { email: `${id}@example.com`, password: PASSWORD } })).body.accessToken;
  }
  const save = (who, match, body) => app.request('PATCH', `/matches/${match}/video`, { token: tokens[who], body });
  const read = (match, who) => app.request('GET', `/matches/${match}/video`, { token: tokens[who] });
  const live = async () => (await app.request('GET', '/streams')).body.items.map((s) => `${s.matchId}:${s.videoId}`).sort();
  return { app, store, clock, save, read, live };
}

test('the organiser links, marks live, replaces and ends the video of a match', async (t) => {
  const { app, save, read, live, clock, store } = await setup(t);
  assert.deepEqual((await read('a')).body, { stream: null, canManage: false });
  assert.equal((await read('a', 'org')).body.canManage, true);
  assert.equal((await app.request('GET', '/matches/a/video', { token: 'expired' })).status, 401);

  const first = await save('org', 'a', { provider: 'youtube', url: 'https://youtu.be/aaaaaaaaaaa?si=track', expectedVersion: 0 });
  assert.equal(first.status, 200);
  assert.deepEqual(
    [first.body.stream.playbackUrl, first.body.stream.status, first.body.stream.version, first.body.stream.matchId],
    ['https://www.youtube.com/watch?v=aaaaaaaaaaa', 'scheduled', 1, 'a'],
  );
  assert.deepEqual(await live(), [], 'a saved link is not live yet');

  assert.equal((await save('org', 'a', { state: 'live', expectedVersion: 1 })).body.stream.version, 2);
  assert.equal((await save('solo', 'b', { url: 'https://youtube.com/live/bbbbbbbbbbb', state: 'live', expectedVersion: 0 })).status, 200);
  assert.deepEqual(await live(), ['a:aaaaaaaaaaa', 'b:bbbbbbbbbbb'], 'each match keeps its own video');

  // A second phone that still shows version 1 must not overwrite the change.
  const stale = await save('org', 'a', { url: 'https://youtu.be/ccccccccccc', expectedVersion: 1 });
  assert.equal(stale.status, 409);
  assert.equal(stale.body.error.code, 'STREAM_CHANGED');
  assert.equal(stale.body.error.details.stream.videoId, 'aaaaaaaaaaa');
  assert.equal((await save('org', 'a', { url: 'https://youtu.be/ccccccccccc', expectedVersion: 0 })).status, 409);

  const replaced = await save('org', 'a', { url: 'https://youtu.be/ccccccccccc', expectedVersion: 2 });
  assert.deepEqual([replaced.body.stream.videoId, replaced.body.stream.status], ['ccccccccccc', 'live']);
  assert.equal(store.__state.streams.length, 2, 'one video per match');

  await save('org', 'a', { state: 'ended', expectedVersion: 3 });
  assert.deepEqual(await live(), ['b:bbbbbbbbbbb']);
  assert.equal((await read('a')).body.stream.status, 'ended', 'the video can still be watched');

  clock.at += 13 * 60 * 60 * 1000;
  assert.deepEqual(await live(), [], 'a forgotten video does not stay live for ever');
  assert.equal((await read('b')).body.stream.status, 'ended');
});

test('others cannot change the video and wrong input is refused', async (t) => {
  const { app, save } = await setup(t);
  const link = { url: 'https://youtu.be/aaaaaaaaaaa', expectedVersion: 0 };
  assert.equal((await save('raj', 'a', link)).status, 403, 'a scorer only scores');
  assert.equal((await save('solo', 'a', link)).status, 403);
  assert.equal((await app.request('PATCH', '/matches/a/video', { body: link })).status, 401);
  assert.equal((await save('org', 'nope', link)).status, 404);
  assert.equal((await save('org', 'a', { url: 'https://vimeo.com/1', expectedVersion: 0 })).status, 422);
  assert.equal((await save('org', 'a', { state: 'live', expectedVersion: 0 })).status, 422, 'no link yet');
  assert.equal((await save('org', 'a', { ...link, state: 'on air' })).status, 422);
  assert.equal((await save('org', 'a', { ...link, provider: 'hls' })).status, 422);
});
