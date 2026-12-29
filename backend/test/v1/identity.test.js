import test from 'node:test';
import assert from 'node:assert/strict';
import {
  isDefaultUsername,
  rethrowIdentityConflict,
  suggestUsername,
  validateEmail,
} from '../../src/v1/identity.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

async function signUp(app, phone) {
  await app.request('POST', '/auth/otp/send', { body: { phone } });
  const res = await app.request('POST', '/auth/otp/verify', { body: { phone, code: '123456' } });
  assert.equal(res.status, 200, JSON.stringify(res.body));
  return res.body;
}

test('email rules reject blanks, typos and the phone stand-in address', () => {
  assert.equal(validateEmail(' Asha@Example.COM '), 'asha@example.com');
  for (const bad of ['', undefined, 'asha', 'asha@', 'asha@x', 'a b@x.com', 'a@b@c.com', 'phone_91@phone.actiscore.local']) {
    assert.throws(() => validateEmail(bad), (err) => err.status === 422 && err.details.field === 'email', String(bad));
  }
});

test('suggested usernames use the name plus a number and skip taken ones', async () => {
  const store = createMemoryStore();
  store.seedUser({ username: 'asha_rao_1111' });
  const picks = [1111, 2222];
  assert.equal(await suggestUsername(store, 'Asha Rao!', () => picks.shift()), 'asha_rao_2222');
  assert.equal(await suggestUsername(store, 'asha_rao_1111', () => 3333), 'asha_rao_3333');
  assert.equal(await suggestUsername(store, '\u0906\u0936\u093e', () => 4444), 'player_4444');
  const long = await suggestUsername(store, 'x'.repeat(80));
  assert.match(long, /^[a-z0-9_]{3,24}$/);
  assert.equal(isDefaultUsername('user_ab12cd'), true);
  assert.equal(isDefaultUsername('user_friendly'), false);
});

test('database uniqueness errors become friendly conflicts', () => {
  const raise = (err) => () => rethrowIdentityConflict(err);
  assert.throws(raise({ code: '23505', constraint: 'uq_users_username_lower' }), { code: 'USERNAME_TAKEN' });
  assert.throws(raise({ code: '23505', constraint: 'users_email_key' }), { code: 'EMAIL_TAKEN' });
  assert.throws(raise(new Error('boom')), /boom/);
});

test('username check, onboarding conflicts, profile edits and refresh', async (t) => {
  const store = createMemoryStore();
  const app = await startTestApp({ store, otpRandomInt: () => 123456 });
  t.after(() => app.close());
  store.seedUser({ username: 'laksh_1234', email: 'taken@example.com' });
  const session = await signUp(app, '9876543210');
  const token = session.accessToken;

  const free = await app.request('GET', '/auth/username-check?username=laksh_9999', { token });
  assert.equal(free.status, 200);
  assert.deepEqual(free.body, { username: 'laksh_9999', available: true, suggestion: null });

  const taken = await app.request('GET', '/auth/username-check?username=LAKSH_1234&name=Laksh', { token });
  assert.equal(taken.body.available, false);
  assert.match(taken.body.suggestion, /^laksh_\d{4,6}$/);
  assert.equal((await app.request('GET', '/auth/username-check?username=a!')).status, 422);

  const body = { name: 'Laksh', username: 'laksh_1234', email: 'laksh@example.com' };
  const clash = await app.request('POST', '/auth/onboarding', { token, body });
  assert.equal(clash.status, 409);
  assert.equal(clash.body.error.code, 'USERNAME_TAKEN');
  assert.equal(clash.body.error.message, 'This username is already taken. Please choose a different one.');
  assert.match(clash.body.error.details.suggestion, /^laksh_/);

  const mailClash = await app.request('POST', '/auth/onboarding', {
    token,
    body: { ...body, username: 'laksh_9999', email: 'Taken@example.com' },
  });
  assert.equal(mailClash.status, 409);
  assert.equal(mailClash.body.error.code, 'EMAIL_TAKEN');

  // No username sent: the server makes one from the name.
  const done = await app.request('POST', '/auth/onboarding', {
    token,
    body: { name: 'Laksh', email: 'laksh@example.com' },
  });
  assert.equal(done.status, 200, JSON.stringify(done.body));
  assert.match(done.body.user.username, /^laksh_\d{4,6}$/);

  // The player can change the username later, and their own one stays "available".
  const edited = await app.request('PATCH', '/me', { token, body: { username: 'laksh_king', email: 'new@example.com' } });
  assert.equal(edited.status, 200);
  assert.equal(edited.body.user.username, 'laksh_king');
  assert.equal(edited.body.user.email, 'new@example.com');
  const own = await app.request('GET', '/auth/username-check?username=laksh_king', { token });
  assert.equal(own.body.available, true);
  assert.equal((await app.request('PATCH', '/me', { token, body: { email: '' } })).status, 422);
  assert.equal(
    (await app.request('PATCH', '/me', { token, body: { email: 'taken@example.com' } })).body.error.code,
    'EMAIL_TAKEN',
  );

  // Refreshing must hand the account back, or the app forgets who is signed in.
  const refreshed = await app.request('POST', '/auth/refresh', { body: { refreshToken: session.refreshToken } });
  assert.equal(refreshed.status, 200);
  assert.equal(refreshed.body.user.id, session.user.id);
  assert.equal(refreshed.body.user.name, 'Laksh');
  assert.equal(refreshed.body.user.onboardingCompleted, true);
  assert.ok(!('password_hash' in refreshed.body.user));
});
