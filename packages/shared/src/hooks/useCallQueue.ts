'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { doc, onSnapshot, setDoc, updateDoc } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import {
  FAMILY_CALL_PAUSE_MS,
  FAMILY_CALL_RING_TIMEOUT_SECONDS,
  MAX_FAMILY_CALL_QUEUE_SIZE,
  RELATIONSHIP_ORDER,
  getFamilyMemberRole,
} from '../constants';
import { ringPhones } from '../ringPhones';
import { registerCallParticipants, updateCallStatus } from '../useWebRTC';
import { CallSessionStatus, CallType, FamilyMember } from '../types';

export type CallQueueMemberStatus = 'waiting' | 'calling' | 'answered' | 'skipped' | 'no_answer';

export interface CallQueueState {
  members: FamilyMember[];
  statuses: Record<string, CallQueueMemberStatus>;
  /** Who is being called, or was called last. */
  currentIndex: number;
  /** Who is called in a moment, during the pause after an answered call. */
  nextIndex: number | null;
  /** The answered call. Null while a phone rings. */
  currentCallId: string | null;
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
  nextMember: FamilyMember | null;
  hasNext: boolean;
  /** Calls everyone in turn, whether or not anyone answers. */
  startQueue: (members: FamilyMember[]) => void;
  /** Calls someone from the list now, out of turn or again. */
  callNow: (uid: string) => void;
  /** Leaves the person being called, or ends the pause. */
  callNext: () => void;
  /** The answered call is over. The next person is called after a pause. */
  callFinished: () => void;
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
  currentIndex: 0,
  nextIndex: null,
  currentCallId: null,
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

/** Next down the list. After the end come the people the caller jumped over. */
function nextWaiting({ members, statuses, currentIndex }: CallQueueState): number | null {
  for (let step = 1; step < members.length; step += 1) {
    const index = (currentIndex + step) % members.length;
    if (statuses[members[index].uid] === 'waiting') return index;
  }
  return null;
}

type Unanswered = 'skipped' | 'no_answer';

export function useCallQueue({
  groupId,
  groupAdminUid,
  callerUid,
  callerName,
  callType,
}: UseCallQueueOptions): UseCallQueueReturn {
  const [state, setState] = useState<CallQueueState>(IDLE_STATE);
  /** The newest state, for work that finishes between two renders. */
  const latest = useRef(state);
  const queueSessionId = useRef('');
  /** The phone that rings. */
  const ringing = useRef<{ callId: string; unsubscribe: () => void } | null>(null);
  /** Ends the ringing, or the pause before the next person. */
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  /** Counts the moves down the list, so late work can tell it is too late. */
  const turn = useRef(0);

  const update = useCallback((patch: Partial<CallQueueState>) => {
    latest.current = { ...latest.current, ...patch };
    setState(latest.current);
  }, []);

  /** Stops whatever is under way, before the next step. */
  const leave = useCallback((result: Unanswered) => {
    turn.current += 1;
    if (timer.current) clearTimeout(timer.current);
    if (ringing.current) {
      ringing.current.unsubscribe();
      void closeCall(ringing.current.callId, result);
      ringing.current = null;
    }
  }, []);

  // Leaving the page must not leave the family's phones ringing.
  useEffect(() => () => leave('skipped'), [leave]);

  const finish = useCallback(
    (result: Unanswered) => {
      leave(result);
      update({
        statuses: replaceCalling(latest.current.statuses, result),
        nextIndex: null,
        isActive: false,
        isComplete: true,
      });
    },
    [leave, update]
  );

  const callPerson = useCallback(
    async (index: number, left: Unanswered) => {
      leave(left);
      const thisTurn = turn.current;
      const { members, statuses } = latest.current;
      const member = members[index];
      update({
        currentIndex: index,
        nextIndex: null,
        statuses: { ...replaceCalling(statuses, left), [member.uid]: 'calling' },
      });

      const moveOn = (result: Unanswered) => {
        if (turn.current !== thisTurn) return;
        const next = nextWaiting(latest.current);
        if (next === null) finish(result);
        else void callPerson(next, result);
      };

      const callId = `famcall_${queueSessionId.current}_${thisTurn}_${member.uid}`;
      try {
        await registerCallParticipants(callId, [callerUid, member.uid]);
        await setDoc(doc(getDb(), 'callSessions', callId), {
          queueSessionId: queueSessionId.current,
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
      } catch (error) {
        // One person who can't be called must not stop the rest from ringing.
        console.error('Could not call this person', error);
        moveOn('skipped');
        return;
      }
      if (turn.current !== thisTurn) {
        // The caller picked someone else, or stopped, while this was being set up.
        void closeCall(callId, 'skipped');
        return;
      }

      timer.current = setTimeout(
        () => moveOn('no_answer'),
        FAMILY_CALL_RING_TIMEOUT_SECONDS * 1000
      );
      const forget = () => {
        ringing.current?.unsubscribe();
        ringing.current = null;
      };
      ringing.current = {
        callId,
        unsubscribe: onSnapshot(
          doc(getDb(), 'callSessions', callId),
          (snap) => {
            const status = snap.data()?.status as CallSessionStatus | undefined;
            if (!status || status === 'ringing' || turn.current !== thisTurn) return;
            forget();
            if (status === 'active') {
              if (timer.current) clearTimeout(timer.current);
              update({
                currentCallId: callId,
                statuses: { ...latest.current.statuses, [member.uid]: 'answered' },
              });
            } else {
              moveOn('skipped');
            }
          },
          (error) => console.error('[call] session listener failed:', error)
        ),
      };
      void ringPhones(callId);
    },
    [callType, callerName, callerUid, finish, groupId, leave, update]
  );

  const startQueue = useCallback(
    (allMembers: FamilyMember[]) => {
      const members = orderMembersForQueue(allMembers, groupAdminUid, callerUid);
      if (members.length === 0) return;
      queueSessionId.current = `famqueue_${Date.now()}_${callerUid}`;
      update({
        ...IDLE_STATE,
        members,
        statuses: Object.fromEntries(members.map((m) => [m.uid, 'waiting' as const])),
        isActive: true,
      });
      void callPerson(0, 'skipped');
    },
    [callPerson, callerUid, groupAdminUid, update]
  );

  const callNow = useCallback(
    (uid: string) => {
      const { members, statuses, isActive, currentCallId } = latest.current;
      const index = members.findIndex((m) => m.uid === uid);
      if (index < 0 || !isActive || currentCallId || statuses[uid] === 'calling') return;
      void callPerson(index, 'skipped');
    },
    [callPerson]
  );

  const callNext = useCallback(() => {
    const { isActive, currentCallId, nextIndex } = latest.current;
    if (!isActive || currentCallId) return;
    const next = nextIndex ?? nextWaiting(latest.current);
    if (next === null) finish('skipped');
    else void callPerson(next, 'skipped');
  }, [callPerson, finish]);

  const callFinished = useCallback(() => {
    const { isActive, currentCallId } = latest.current;
    if (!isActive || !currentCallId) return;
    void closeCall(currentCallId, 'ended');
    const next = nextWaiting(latest.current);
    update({ currentCallId: null, nextIndex: next });
    if (next === null) finish('skipped');
    else timer.current = setTimeout(callNext, FAMILY_CALL_PAUSE_MS);
  }, [callNext, finish, update]);

  const endEntireQueue = useCallback(() => finish('skipped'), [finish]);

  const reset = useCallback(() => {
    leave('skipped');
    update(IDLE_STATE);
  }, [leave, update]);

  return {
    ...state,
    currentMember: state.members[state.currentIndex] ?? null,
    nextMember: state.nextIndex === null ? null : state.members[state.nextIndex],
    hasNext: state.nextIndex !== null || nextWaiting(state) !== null,
    startQueue,
    callNow,
    callNext,
    callFinished,
    endEntireQueue,
    reset,
  };
}
