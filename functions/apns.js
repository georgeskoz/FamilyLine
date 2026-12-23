import { sign } from 'node:crypto';
import http2 from 'node:http2';

const HOSTS = {
  production: 'https://api.push.apple.com',
  development: 'https://api.sandbox.push.apple.com',
};

/** Apple refuses these tokens for good, so they should be deleted. */
const DEAD_TOKEN_REASONS = new Set(['BadDeviceToken', 'DeviceTokenNotForTopic', 'Unregistered']);

const base64url = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');

/** Signs the short-lived JWT that Apple's push service asks for. */
export function createProviderToken({ key, keyId, teamId, nowMs = Date.now() }) {
  const unsigned = `${base64url({ alg: 'ES256', kid: keyId })}.${base64url({
    iss: teamId,
    iat: Math.floor(nowMs / 1000),
  })}`;
  const signature = sign('sha256', Buffer.from(unsigned), { key, dsaEncoding: 'ieee-p1363' });
  return `${unsigned}.${signature.toString('base64url')}`;
}

/** Apple accepts a token for an hour and refuses new ones made too often. */
const TOKEN_REUSE_MS = 40 * 60_000;
let cached;

export function reusableProviderToken({ key, keyId, teamId, nowMs = Date.now() }) {
  const madeWith = `${keyId}/${teamId}/${key}`;
  if (cached?.madeWith !== madeWith || nowMs - cached.madeAtMs > TOKEN_REUSE_MS) {
    cached = {
      madeWith,
      madeAtMs: nowMs,
      token: createProviderToken({ key, keyId, teamId, nowMs }),
    };
  }
  return cached.token;
}

/**
 * Sends a VoIP push, which wakes the app even when it is closed. Firebase
 * Cloud Messaging cannot send this kind, so it goes to Apple directly.
 */
export async function sendVoipPush({
  token,
  environment,
  bundleId,
  providerToken,
  payload,
  expiresAtMs,
  origin = HOSTS[environment] ?? HOSTS.production,
  timeoutMs = 10_000,
}) {
  const client = http2.connect(origin);
  try {
    return await new Promise((resolve, reject) => {
      client.on('error', reject);
      const request = client.request({
        ':method': 'POST',
        ':path': `/3/device/${token}`,
        authorization: `bearer ${providerToken}`,
        'apns-topic': `${bundleId}.voip`,
        'apns-push-type': 'voip',
        'apns-priority': '10',
        'apns-expiration': String(Math.floor(expiresAtMs / 1000)),
      });
      request.setTimeout(timeoutMs, () => {
        request.close();
        reject(new Error('Apple push service timed out'));
      });
      request.on('error', reject);

      let status = 0;
      let body = '';
      request.on('response', (headers) => {
        status = headers[':status'];
      });
      request.setEncoding('utf8');
      request.on('data', (chunk) => {
        body += chunk;
      });
      request.on('end', () => {
        let reason;
        try {
          reason = JSON.parse(body).reason;
        } catch {
          // Success has an empty body.
        }
        resolve({
          ok: status === 200,
          status,
          reason,
          tokenIsDead: status === 410 || DEAD_TOKEN_REASONS.has(reason),
        });
      });
      request.end(JSON.stringify(payload));
    });
  } finally {
    client.close();
  }
}
