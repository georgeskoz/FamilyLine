'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { doc, onSnapshot, setDoc, updateDoc } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import { CALL_RING_TIMEOUT_MS } from '../callSession';
import { MAX_FAMILY_CALL_QUEUE_SIZE, RELATIONSHIP_ORDER, getFamilyMemberRole } from '../constants';
import { ringPhones } from '../ringPhones';
import { registerCallParticipants, updateCallStatus } from '../useWebRTC';
import { CallSessionStatus, CallType, FamilyMember } from '../types';

export type CallQueueMemberStatus = 'calling' | 'answered' | 'skipped' | 'no_answer';

export interface CallQueueState {
  members: FamilyMember[];
  statuses: Record<string, CallQueueMemberStatus>;
  /** The answered call. Null while phones are still ringing. */
  currentCallId: string | null;
  answeredUid: string | null;
  isActive: boolean;
  isComplete: boolean;
}

export interface UseCallQueueOptions {
  groupId: string;
  groupAdminUid: string;
  callerUid: string;
  callerName: string;
  callType: CallType;
}

export interface UseCallQueueReturn extends CallQueueState {
  currentMember: FamilyMember | null;
  /** Rings everyone at once. The first to answer gets the call. */
  startQueue: (members: FamilyMember[]) => void;
  /** Stops every phone that still rings, or hangs up the answered call. */
  endEntireQueue: () => void;
  reset: () => void;
}

export function orderMembersForQueue(
  members: FamilyMember[],
  groupAdminUid: string,
  selfUid: string
): FamilyMember[] {
  const others = members.filter((m) => m.uid !== selfUid);
  const ordered: FamilyMember[] = [];
  const seen = new Set<string>();

  for (const rel of RELATIONSHIP_ORDER) {
    const chunk = others
      .filter((m) => {
        if (m.relationshipPending || seen.has(m.uid)) return false;
        const role = getFamilyMemberRole(m, groupAdminUid);
        if (rel === 'admin') return role === 'admin';
        return m.relationship === rel && role !== 'admin';
      })
      .sort((a, b) => a.displayName.localeCompare(b.displayName));

    for (const member of chunk) {
      ordered.push(member);
      seen.add(member.uid);
    }
  }

  const remaining = others
    .filter((m) => !seen.has(m.uid))
    .sort((a, b) => a.displayName.localeCompare(b.displayName));
  ordered.push(...remaining);

  return ordered.slice(0, MAX_FAMILY_CALL_QUEUE_SIZE);
}

/** Full ordered list before the 15-member cap (for pre-call warnings). */
export function listFamilyCallCandidates(
  members: FamilyMember[],
  groupAdminUid: string,
  selfUid: string
): FamilyMember[] {
  const others = members.filter((m) => m.uid !== selfUid);
  const ordered: FamilyMember[] = [];
  const seen = new Set<string>();

  for (const rel of RELATIONSHIP_ORDER) {
    const chunk = others
      .filter((m) => {
        if (m.relationshipPending || seen.has(m.uid)) return false;
        const role = getFamilyMemberRole(m, groupAdminUid);
        if (rel === 'admin') return role === 'admin';
        return m.relationship === rel && role !== 'admin';
      })
      .sort((a, b) => a.displayName.localeCompare(b.displayName));

    for (const member of chunk) {
      ordered.push(member);
      seen.add(member.uid);
    }
  }

  const remaining = others
    .filter((m) => !seen.has(m.uid))
    .sort((a, b) => a.displayName.localeCompare(b.displayName));
  ordered.push(...remaining);
  return ordered;
}

const IDLE_STATE: CallQueueState = {
  members: [],
  statuses: {},
  currentCallId: null,
  answeredUid: null,
  isActive: false,
  isComplete: false,
};

async function closeCall(callId: string, status: CallSessionStatus) {
  try {
    await updateDoc(doc(getDb(), 'callSessions', callId), { status, endedAt: Date.now() });
  } catch {
    // Session may already be gone
  }
  try {
    await updateCallStatus(callId, 'ended');
  } catch {
    // RTDB path may already be removed
  }
}

const replaceCalling = (
  statuses: Record<string, CallQueueMemberStatus>,
  status: CallQueueMemberStatus
) =>
  Object.fromEntries(
    Object.entries(statuses).map(([uid, s]) => [uid, s === 'calling' ? status : s])
  );

export function useCallQueue({
  groupId,
  groupAdminUid,
  callerUid,
  callerName,
  callType,
}: UseCallQueueOptions): UseCallQueueReturn {
  const [state, setState] = useState<CallQueueState>(IDLE_STATE);
  /** The phones that ring: call id to how to stop listening to that call. */
  const ringing = useRef(new Map<string, () => void>());
  /** Changes when the family call stops ringing, so late work can tell. */
  const round = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const answeredCallId = useRef<string | null>(null);

  const stopRinging = useCallback((status: 'skipped' | 'no_answer') => {
    round.current += 1;
    if (timer.current) clearTimeout(timer.current);
    for (const [callId, unsubscribe] of ringing.current) {
      unsubscribe();
      void closeCall(callId, status);
    }
    ringing.current.clear();
  }, []);

  // Leaving the page must not leave the family's phones ringing.
  useEffect(() => () => stopRinging('skipped'), [stopRinging]);

  /** Ends the ringing with nobody on the line. */
  const finish = useCallback(
    (status: 'skipped' | 'no_answer') => {
      stopRinging(status);
      setState((prev) => ({
        ...prev,
        statuses: replaceCalling(prev.statuses, status),
        currentCallId: null,
        isActive: false,
        isComplete: true,
      }));
    },
    [stopRinging]
  );

  const startQueue = useCallback(
    (allMembers: FamilyMember[]) => {
      const members = orderMembersForQueue(allMembers, groupAdminUid, callerUid);
      if (members.length === 0) return;

      stopRinging('skipped');
      const thisRound = round.current;
      const rings = () => round.current === thisRound;
      const startedAt = Date.now();
      const queueSessionId = `famqueue_${startedAt}_${callerUid}`;
      const waiting = new Set(members.map((m) => m.uid));

      setState({
        ...IDLE_STATE,
        members,
        statuses: Object.fromEntries(members.map((m) => [m.uid, 'calling' as const])),
        isActive: true,
      });
      timer.current = setTimeout(() => finish('no_answer'), CALL_RING_TIMEOUT_MS);

      /** Declined or couldn't be called. The others keep ringing. */
      const personDone = (uid: string) => {
        waiting.delete(uid);
        setState((prev) => ({ ...prev, statuses: { ...prev.statuses, [uid]: 'skipped' } }));
        if (waiting.size === 0) finish('skipped');
      };

      const answered = (callId: string, uid: string) => {
        ringing.current.get(callId)?.();
        ringing.current.delete(callId);
        stopRinging('skipped');
        answeredCallId.current = callId;
        setState((prev) => ({
          ...prev,
          statuses: { ...replaceCalling(prev.statuses, 'skipped'), [uid]: 'answered' },
          currentCallId: callId,
          answeredUid: uid,
        }));
      };

      const ring = async (member: FamilyMember, index: number) => {
        const callId = `famcall_${queueSessionId}_${index}_${member.uid}`;
        await registerCallParticipants(callId, [callerUid, member.uid]);
        await setDoc(doc(getDb(), 'callSessions', callId), {
          queueSessionId,
          groupId,
          callerUid,
          callerName,
          receiverUid: member.uid,
          receiverName: member.displayName,
          receiverUids: [member.uid],
          type: callType,
          status: 'ringing',
          startedAt: Date.now(),
          answeredAt: null,
          endedAt: null,
          sequentialFamilyCall: true,
          queuePosition: index + 1,
          queueSize: members.length,
        });
        if (!rings()) {
          // Someone answered, or the caller stopped, while this was being set up.
          await closeCall(callId, 'skipped');
          return;
        }
        ringing.current.set(callId, () => {});
        const unsubscribe = onSnapshot(
          doc(getDb(), 'callSessions', callId),
          (snap) => {
            const status = snap.data()?.status as CallSessionStatus | undefined;
            if (!status || !ringing.current.has(callId)) return;
            if (status === 'active') {
              answered(callId, member.uid);
            } else if (status !== 'ringing') {
              ringing.current.get(callId)?.();
              ringing.current.delete(callId);
              personDone(member.uid);
            }
          },
          (error) => console.error('[call] session listener failed:', error)
        );
        ringing.current.set(callId, unsubscribe);
        void ringPhones(callId);
      };

      members.forEach((member, index) => {
        ring(member, index).catch((error) => {
          // One person who can't be called must not stop the rest from ringing.
          console.error('Could not call this person', error);
          if (rings()) personDone(member.uid);
        });
      });
    },
    [callType, callerName, callerUid, finish, groupAdminUid, groupId, stopRinging]
  );

  const endEntireQueue = useCallback(() => {
    if (answeredCallId.current) void closeCall(answeredCallId.current, 'ended');
    answeredCallId.current = null;
    finish('skipped');
  }, [finish]);

  const reset = useCallback(() => {
    stopRinging('skipped');
    answeredCallId.current = null;
    setState(IDLE_STATE);
  }, [stopRinging]);

  return {
    ...state,
    currentMember: state.members.find((m) => m.uid === state.answeredUid) ?? null,
    startQueue,
    endEntireQueue,
    reset,
  };
}
