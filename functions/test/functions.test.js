import assert from 'node:assert/strict';
import { generateKeyPairSync, verify } from 'node:crypto';
import http2 from 'node:http2';
import { after, before, beforeEach, describe, test } from 'node:test';
import { createProviderToken, reusableProviderToken, sendVoipPush } from '../apns.js';
import { sendAndroidPush } from '../fcm.js';
import { MAX_CALL_AGE_MS, ringReceiver } from '../incomingCall.js';

const NOW = 1_760_000_000_000;

describe('Apple push', () => {
  let server;
  let origin;
  let received;
  let reply;

  before(async () => {
    server = http2.createServer();
    server.on('stream', (stream, headers) => {
      let body = '';
      stream.on('data', (chunk) => (body += chunk));
      stream.on('end', () => {
        received = { headers, body: JSON.parse(body) };
        stream.respond({ ':status': reply.status });
        stream.end(reply.body ?? '');
      });
    });
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    origin = `http://127.0.0.1:${server.address().port}`;
  });
  after(() => server.close());

  const send = () =>
    sendVoipPush({
      token: 'abc',
      environment: 'production',
      bundleId: 'com.example.app',
      providerToken: 'jwt',
      payload: { callId: 'c' },
      expiresAtMs: NOW,
      origin,
    });

  test('the key signs a token Apple can verify', () => {
    const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
    const key = privateKey.export({ type: 'pkcs8', format: 'pem' });
    const jwt = createProviderToken({ key, keyId: 'KEY', teamId: 'TEAM', nowMs: NOW });
    const [header, claims, signature] = jwt.split('.');
    const decode = (part) => JSON.parse(Buffer.from(part, 'base64url'));
    assert.deepEqual(decode(header), { alg: 'ES256', kid: 'KEY' });
    assert.deepEqual(decode(claims), { iss: 'TEAM', iat: NOW / 1000 });
    assert.ok(
      verify(
        'sha256',
        Buffer.from(`${header}.${claims}`),
        { key: publicKey, dsaEncoding: 'ieee-p1363' },
        Buffer.from(signature, 'base64url')
      )
    );
  });

  test('reuses its token for 40 minutes', () => {
    const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
    const key = privateKey.export({ type: 'pkcs8', format: 'pem' });
    const at = (minutes) =>
      reusableProviderToken({ key, keyId: 'KEY', teamId: 'TEAM', nowMs: NOW + minutes * 60_000 });
    const first = at(0);
    assert.equal(at(39), first);
    assert.notEqual(at(41), first);
  });

  test('sends an urgent VoIP push', async () => {
    reply = { status: 200 };
    const result = await send();
    assert.equal(result.ok, true);
    assert.equal(received.headers[':path'], '/3/device/abc');
    assert.equal(received.headers['apns-topic'], 'com.example.app.voip');
    assert.equal(received.headers['apns-push-type'], 'voip');
    assert.equal(received.headers['apns-priority'], '10');
    assert.equal(received.headers['apns-expiration'], String(NOW / 1000));
    assert.equal(received.headers.authorization, 'bearer jwt');
    assert.deepEqual(received.body, { callId: 'c' });
  });

  test('recognises phones that no longer have the app', async () => {
    reply = { status: 410, body: '{"reason":"Unregistered"}' };
    assert.equal((await send()).tokenIsDead, true);
    reply = { status: 400, body: '{"reason":"BadDeviceToken"}' };
    assert.equal((await send()).tokenIsDead, true);
    reply = { status: 403, body: '{"reason":"InvalidProviderToken"}' };
    const refused = await send();
    assert.equal(refused.tokenIsDead, false);
    assert.equal(refused.ok, false);
  });
});

describe('Android push', () => {
  const send = (messaging) =>
    sendAndroidPush({
      messaging,
      token: 'abc',
      payload: { callId: 'c', startedAt: NOW },
      expiresAtMs: NOW + 15_000,
      now: () => NOW,
    });
  const refuse = (error) => ({ send: () => Promise.reject(error) });

  test('is urgent, expires, and leaves the ringing to the app', async () => {
    let message;
    const result = await send({ send: async (m) => (message = m) });
    assert.equal(result.ok, true);
    assert.deepEqual(message, {
      token: 'abc',
      data: { callId: 'c', startedAt: String(NOW) },
      android: { priority: 'high', ttl: 15_000 },
    });
  });
  test('recognises phones that no longer have the app', async () => {
    const gone = Object.assign(new Error(), {
      code: 'messaging/registration-token-not-registered',
    });
    assert.equal((await send(refuse(gone))).tokenIsDead, true);
    const busy = Object.assign(new Error(), { code: 'messaging/server-unavailable' });
    const refused = await send(refuse(busy));
    assert.equal(refused.ok, false);
    assert.equal(refused.tokenIsDead, false);
    await assert.rejects(send(refuse(new Error('offline'))), /offline/);
  });
});

describe('ringing the receiver', () => {
  let docs;
  let sent;
  let result;

  /** The few Firestore calls ringReceiver makes. */
  const db = {
    collection: (name) => ({
      doc: (id) => ({
        path: `${name}/${id}`,
        get: async () => ({ data: () => docs[`${name}/${id}`] }),
      }),
      where: (field, _op, value) => ({
        get: async () => {
          const found = Object.entries(docs)
            .filter(([path, data]) => path.startsWith(`${name}/`) && data[field] === value)
            .map(([path, data]) => ({
              id: path.split('/')[1],
              data: () => data,
              ref: { delete: async () => delete docs[path] },
            }));
          return { empty: found.length === 0, docs: found };
        },
      }),
    }),
    runTransaction: (work) =>
      work({
        get: (ref) => ref.get(),
        update: (ref, patch) => (docs[ref.path] = { ...docs[ref.path], ...patch }),
      }),
  };
  const call = {
    status: 'ringing',
    groupId: 'A',
    callerUid: 'ann',
    callerName: 'Ann',
    receiverUid: 'bob',
    type: 'video',
  };
  const ring = (overrides = {}) =>
    ringReceiver({
      db,
      callId: 'c',
      call,
      createdAtMs: NOW,
      now: () => NOW + 1000,
      log: () => {},
      send: async (push) => {
        sent.push(push);
        if (result instanceof Error) throw result;
        return result;
      },
      ...overrides,
    });

  beforeEach(() => {
    sent = [];
    result = { ok: true, status: 200 };
    docs = {
      'users/bob': {},
      'callSessions/c': call,
      'voipTokens/t1': { uid: 'bob', environment: 'production' },
      'voipTokens/t2': { uid: 'bob', environment: 'development' },
      'voipTokens/t3': { uid: 'cat', environment: 'production' },
    };
  });

  test("rings all of the receiver's phones and nobody else's", async () => {
    assert.equal(await ring(), 'sent');
    assert.deepEqual(
      sent.map((p) => [p.token, p.environment]),
      [
        ['t1', 'production'],
        ['t2', 'development'],
      ]
    );
    assert.deepEqual(sent[0].payload, {
      callId: 'c',
      callerName: 'Ann',
      type: 'video',
      startedAt: NOW,
    });
  });
  test('says when the caller is not family', async () => {
    assert.equal(await ring({ call: { ...call, groupId: '' } }), 'sent');
    assert.deepEqual(
      sent.map((p) => p.token),
      ['t1', 't2']
    );
    assert.equal(sent[0].payload.callerName, 'Ann (not in your family)');
    assert.equal(sent[0].payload.outsiderName, 'Ann');
  });
  test('does not ring for a call that is over or too old', async () => {
    docs['callSessions/c'] = { ...call, status: 'ended' };
    assert.equal(await ring(), 'already-over');
    assert.equal(await ring({ now: () => NOW + MAX_CALL_AGE_MS + 1 }), 'too-old');
    assert.equal(await ring({ call: { ...call, status: 'active' } }), 'not-ringing');
    assert.equal(sent.length, 0);
  });
  test('rings once, even if both servers are asked', async () => {
    assert.equal(await ring(), 'sent');
    assert.equal(await ring(), 'already-rung');
    assert.equal(sent.length, 2);
  });
  test('respects the notifications switch', async () => {
    docs['users/bob'] = { notificationsEnabled: false };
    assert.equal(await ring(), 'notifications-off');
    assert.equal(sent.length, 0);
  });
  test('does not ring for someone the receiver blocked', async () => {
    docs['users/bob'] = { blockedPeople: { [call.callerUid]: 'Ann' } };
    assert.equal(await ring(), 'blocked');
    assert.deepEqual(sent, []);
  });

  test('forgets phones that no longer have the app', async () => {
    result = { ok: false, status: 410, tokenIsDead: true };
    assert.equal(await ring(), 'failed');
    assert.equal(docs['voipTokens/t1'], undefined);
    assert.ok(docs['voipTokens/t3']);
  });
  test('a network failure is reported, not thrown', async () => {
    result = new Error('offline');
    assert.equal(await ring(), 'failed');
    assert.ok(docs['voipTokens/t1']);
  });
});
