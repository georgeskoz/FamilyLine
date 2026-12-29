import { getAuthInstance } from './firebaseConfig';

/**
 * Asks the website's server to ring the other person's phones, which works
 * even if their app is closed. Never rejects: an open app rings by itself.
 */
export async function ringPhones(callId: string): Promise<void> {
  try {
    const token = await getAuthInstance().currentUser?.getIdToken();
    if (!token) return;
    const response = await fetch('/api/calls/ring', {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify({ callId }),
      keepalive: true,
    });
    if (!response.ok) console.warn('[calls] could not ring closed phones:', response.status);
  } catch (err) {
    console.warn('[calls] could not ring closed phones:', err);
  }
}
