/** Shared WebRTC signaling helpers for RTDB `/calls/{id}/`. */

export interface IceCandidatePayload {
  candidate: string;
  sdpMid?: string | null;
  sdpMLineIndex?: number | null;
}

export function decodeCallSignal(value: unknown): Record<string, unknown> | null {
  if (value == null) return null;
  try {
    if (typeof value === 'string') {
      if (!value) return null;
      const decoded = JSON.parse(value) as unknown;
      if (decoded && typeof decoded === 'object' && !Array.isArray(decoded)) {
        return decoded as Record<string, unknown>;
      }
      return null;
    }
    if (typeof value === 'object' && !Array.isArray(value)) {
      return value as Record<string, unknown>;
    }
  } catch {
    return null;
  }
  return null;
}

/**
 * Normalize ICE from flutter_webrtc (flat) or simple-peer (nested `candidate` object).
 */
export function flattenIceCandidate(data: unknown): IceCandidatePayload | null {
  if (!data || typeof data !== 'object') return null;
  const record = data as Record<string, unknown>;
  const raw = record.candidate;
  if (typeof raw === 'string') {
    if (!raw) return null;
    return {
      candidate: raw,
      sdpMid: (record.sdpMid as string | null | undefined) ?? null,
      sdpMLineIndex: typeof record.sdpMLineIndex === 'number' ? record.sdpMLineIndex : null,
    };
  }
  if (raw && typeof raw === 'object') {
    const nested = raw as Record<string, unknown>;
    const candidate = nested.candidate;
    if (typeof candidate !== 'string' || !candidate) return null;
    const mid = nested.sdpMid ?? record.sdpMid;
    const index = nested.sdpMLineIndex ?? record.sdpMLineIndex;
    return {
      candidate,
      sdpMid: typeof mid === 'string' ? mid : null,
      sdpMLineIndex: typeof index === 'number' ? index : null,
    };
  }
  return null;
}

/** Shape simple-peer expects when applying a remote ICE candidate. */
export function toSimplePeerIceSignal(ice: IceCandidatePayload): {
  type: 'candidate';
  candidate: {
    candidate: string;
    sdpMid?: string;
    sdpMLineIndex?: number;
  };
} {
  return {
    type: 'candidate',
    candidate: {
      candidate: ice.candidate,
      ...(ice.sdpMid != null ? { sdpMid: ice.sdpMid } : {}),
      ...(ice.sdpMLineIndex != null ? { sdpMLineIndex: ice.sdpMLineIndex } : {}),
    },
  };
}

export const INCOMING_CALL_MAX_AGE_MS = 60_000;

export function isFreshIncomingCall(input: {
  status?: string;
  callerUid?: string;
  receiverUid?: string;
  receiverUids?: string[];
  startedAt?: number;
  localUid: string;
  nowMs: number;
  maxAgeMs?: number;
}): boolean {
  if (input.status !== 'ringing') return false;
  if (!input.localUid || input.callerUid === input.localUid) return false;
  const isReceiver =
    input.receiverUid === input.localUid ||
    (Array.isArray(input.receiverUids) && input.receiverUids.includes(input.localUid));
  if (!isReceiver) return false;
  const startedAt = input.startedAt ?? 0;
  return input.nowMs - startedAt <= (input.maxAgeMs ?? INCOMING_CALL_MAX_AGE_MS);
}
