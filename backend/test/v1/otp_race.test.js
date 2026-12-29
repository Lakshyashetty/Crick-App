import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from './helpers/memoryStore.js';
import { createJobQueue } from '../../src/v1/queue.js';
import { createOtpService } from '../../src/v1/otp.js';

const ENV = {
  APP_ENV: 'test',
  OTP_HMAC_KEY: 'test-otp-hmac-key-0123456789',
  CREDENTIAL_ENCRYPTION_KEY: 'test-credential-encryption-key-0123456789',
};

/** A provider that records who got which code. */
function recordingProvider() {
  const sent = [];
  return {
    sent,
    async send(job, payload) {
      sent.push({ to: job.recipient, code: payload.code });
      return { providerMessageId: `m_${sent.length}`, providerAccountId: 'acc' };
    },
  };
}

test('two people asking at the same moment each get their own code', async () => {
  const store = createMemoryStore();
  const provider = recordingProvider();
  const queue = createJobQueue({ store, providerManager: provider, env: ENV, logger: { warn() {} } });
  const codes = ['111111', '222222'];
  const otp = createOtpService({ store, queue, env: ENV, randomInt: () => Number(codes.shift()) });

  // Hold the first request just before it sends, so the second one runs its
  // whole send while the first job is still waiting in the queue.
  let release;
  const gate = new Promise((resolve) => {
    release = resolve;
  });
  const realRequeue = store.requeueExpiredLeases.bind(store);
  let calls = 0;
  store.requeueExpiredLeases = async (timestamp) => {
    calls += 1;
    if (calls === 1) await gate;
    return realRequeue(timestamp);
  };

  const first = otp.request({ phone: '9876500001', ipHash: 'a' });
  await new Promise((resolve) => setTimeout(resolve, 10));
  const second = await otp.request({ phone: '9876500002', ipHash: 'b' });
  assert.equal(second.ok, true);
  release();
  const firstResult = await first;
  assert.equal(firstResult.ok, true);

  assert.deepEqual(
    provider.sent.map((m) => [m.to, m.code]).sort(),
    [
      ['+919876500001', '111111'],
      ['+919876500002', '222222'],
    ],
    'no one gets the other person’s code',
  );

  // And each code logs in only its own number.
  const wrongNumber = await otp
    .verify({ challengeId: second.challengeId, code: '111111' })
    .catch((err) => err.code);
  assert.equal(wrongNumber, 'OTP_INVALID');
  const ok = await otp.verify({ challengeId: second.challengeId, code: '222222' });
  assert.equal(ok.user.phone_e164, '+919876500002');
});

test('a notification drain never sends a login code', async () => {
  const store = createMemoryStore();
  const provider = recordingProvider();
  const queue = createJobQueue({ store, providerManager: provider, env: ENV, logger: { warn() {} } });
  await queue.enqueue({
    category: 'AUTH_OTP',
    recipient: '+919876500003',
    templateKey: 'AUTH_LOGIN_OTP',
    payload: { code: '333333' },
    priority: 1,
    maxAttempts: 1,
    idempotencyKey: 'otp:x',
  });
  await queue.enqueue({
    category: 'MATCH_UPDATE',
    recipient: '+919876500004',
    templateKey: 'MATCH_UPDATE',
    payload: { text: 'hello' },
    priority: 5,
    maxAttempts: 3,
    idempotencyKey: 'outbox:y',
  });
  const summary = await queue.drain({ limit: 5 });
  assert.equal(summary.claimed, 1);
  assert.deepEqual(provider.sent.map((m) => m.to), ['+919876500004']);
});
