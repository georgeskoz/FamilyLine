import assert from 'node:assert/strict';
import { describe, test } from 'node:test';
import { createRelayServers, isInCall } from '../callRelay.js';

describe('who may use the call relay', () => {
  const allowed = (call, { uid = 'bob', ...rest } = {}) => {
    const db = { collection: () => ({ doc: () => ({ get: async () => ({ data: () => call }) }) }) };
    return isInCall({ db, callId: 'c-1', uid, ...rest });
  };
  const call = { status: 'ringing', callerUid: 'ann', receiverUids: ['bob'] };

  test('both people in a call that is ringing or running', async () => {
    assert.equal(await allowed(call), true);
    assert.equal(await allowed(call, { uid: 'ann' }), true);
    assert.equal(await allowed({ ...call, status: 'active' }), true);
  });
  test('nobody else', async () => {
    assert.equal(await allowed(call, { uid: 'cat' }), false);
    assert.equal(await allowed({ ...call, status: 'ended' }), false);
    assert.equal(await allowed(undefined), false);
    for (const callId of [undefined, '', 'a/b', {}]) {
      assert.equal(await allowed(call, { callId }), false);
    }
  });
});

describe('Cloudflare relay', () => {
  const iceServers = [
    { urls: ['stun:stun.cloudflare.com:3478'] },
    { urls: ['turn:turn.cloudflare.com:3478?transport=udp'], username: 'u', credential: 'p' },
  ];
  const create = (response, onRequest = () => {}) =>
    createRelayServers({
      keyId: 'KEY',
      // Secrets pasted into a terminal often end in a line break.
      apiToken: 'TOKEN\n',
      fetch: async (url, options) => {
        onRequest(url, options);
        return response;
      },
    });

  test('asks for a password that outlasts the call', async () => {
    let request;
    const result = await create(Response.json({ iceServers }, { status: 201 }), (url, options) => {
      request = { url, options };
    });
    assert.deepEqual(result, iceServers);
    assert.equal(
      request.url,
      'https://rtc.live.cloudflare.com/v1/turn/keys/KEY/credentials/generate-ice-servers'
    );
    assert.equal(request.options.headers.Authorization, 'Bearer TOKEN');
    assert.deepEqual(JSON.parse(request.options.body), { ttl: 43200 });
  });
  test('reports a refusal or an empty answer', async () => {
    await assert.rejects(create(new Response('', { status: 401 })), /401/);
    await assert.rejects(create(Response.json({ iceServers: [iceServers[0]] })), /no relay/);
  });
});
