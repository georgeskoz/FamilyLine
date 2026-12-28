import { httpsCallable } from 'firebase/functions';
import { STUN_SERVERS } from './constants';
import { getFunctionsInstance } from './firebaseConfig';

/** The other person is waiting, so a slow relay is skipped. */
const RELAY_TIMEOUT_MS = 4000;

/**
 * Servers that help a call connect: a relay when there is one, which carries
 * calls that can't connect directly. Without it, calls still work on most
 * home networks. Never rejects.
 */
export async function getIceServers(callId: string): Promise<RTCIceServer[]> {
  try {
    const getCallRelay = httpsCallable<{ callId: string }, { iceServers: RTCIceServer[] }>(
      getFunctionsInstance(),
      'getCallRelay',
      { timeout: RELAY_TIMEOUT_MS }
    );
    const { iceServers } = (await getCallRelay({ callId })).data;
    if (iceServers.length > 0) return iceServers;
  } catch (err) {
    console.warn('[webrtc] calling without a relay', err);
  }
  return STUN_SERVERS;
}
