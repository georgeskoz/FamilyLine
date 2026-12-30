'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { doc, setDoc, updateDoc } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import {
  FAMILY_CALL_RING_TIMEOUT_SECONDS,
  MAX_FAMILY_CALL_QUEUE_SIZE,
  RELATIONSHIP_ORDER,
  getFamilyMemberRole,
} from '../constants';
import { ringPhones } from '../ringPhones';
import { registerCallParticipants, updateCallStatus } from '../useWebRTC';
import { CallSessionStatus, CallType, FamilyMember } from '../types';

export type CallQueueMemberStatus =
  | 'waiting'
  | 'calling'
  | 'answered'
  | 'skipped'
  | 'no_answer';

export interface CallQueueState {
  members: FamilyMember[];
  currentIndex: number;
  currentCallId: string | null;
  queueSessionId: string | null;
  statuses: Record<string, CallQueueMemberStatus>;
  isActive: boolean;
  isComplete: boolean;
  startedAt: number | null;
  callType: CallType;
  ringSecondsLeft: number;
  groupId: string;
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
  answeredCount: number;
  skippedCount: number;
  startQueue: (members: FamilyMember[]) => Promise<void>;
  markAnswered: () => Promise<void>;
  skipCurrent: () => Promise<void>;
  endCurrentCall: () => Promise<void>;
  endEntireQueue: () => Promise<void>;
  completeNoAnswer: () => Promise<void>;
  advanceAfterCallEnded: () => Promise<void>;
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

function buildInitialStatuses(members: FamilyMember[]): Record<string, CallQueueMemberStatus> {
  return Object.fromEntries(members.map((m) => [m.uid, 'waiting' as const]));
}

function toSessionStatus(result: CallQueueMemberStatus): CallSessionStatus {
  if (result === 'answered') return 'ended';
  if (result === 'no_answer') return 'no_answer';
  if (result === 'skipped') return 'skipped';
  return 'ended';
}

const IDLE_STATE: CallQueueState = {
  members: [],
  currentIndex: -1,
  currentCallId: null,
  queueSessionId: null,
  statuses: {},
  isActive: false,
  isComplete: false,
  startedAt: null,
  callType: 'voice',
  ringSecondsLeft: FAMILY_CALL_RING_TIMEOUT_SECONDS,
  groupId: '',
};

export function useCallQueue({
  groupId,
  groupAdminUid,
  callerUid,
  callerName,
  callType,
}: UseCallQueueOptions): UseCallQueueReturn {
  const [state, setState] = useState<CallQueueState>({
    ...IDLE_STATE,
    callType,
    groupId,
  });
  const stateRef = useRef(state);
  const advancingRef = useRef(false);
  const queueSessionIdRef = useRef<string | null>(null);

  useEffect(() => {
    stateRef.current = state;
  }, [state]);

  useEffect(() => {
    setState((prev) => ({ ...prev, callType, groupId }));
  }, [callType, groupId]);

  const updateFirestoreSession = useCallback(
    async (callId: string | null, patch: Record<string, unknown>) => {
      if (!callId) return;
      try {
        await updateDoc(doc(getDb(), 'callSessions', callId), patch);
      } catch {
        // Session may already be gone
      }
      const status = patch.status;
      if (status === 'active' || status === 'ended' || status === 'ringing') {
        try {
          await updateCallStatus(callId, status);
        } catch {
          // RTDB path may already be removed
        }
      } else if (status === 'no_answer' || status === 'skipped') {
        try {
          await updateCallStatus(callId, 'ended');
        } catch {
          // ignore
        }
      }
    },
    []
  );

  const beginCallAtIndex = useCallback(
    async (
      members: FamilyMember[],
      index: number,
      statuses: Record<string, CallQueueMemberStatus>,
      startedAt: number,
      queueSessionId: string
    ) => {
      // One person who can't be called must not stop the rest from ringing.
      let member = members[index];
      let callId = '';
      while (member) {
        callId = `famcall_${queueSessionId}_${index}_${member.uid}`;
        try {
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
          break;
        } catch (error) {
          console.error('Could not call this person', error);
          statuses = { ...statuses, [member.uid]: 'skipped' };
          index += 1;
          member = members[index];
        }
      }

      if (!member) {
        setState((prev) => ({
          ...prev,
          members,
          currentIndex: index,
          currentCallId: null,
          queueSessionId,
          statuses,
          isActive: false,
          isComplete: true,
          ringSecondsLeft: 0,
        }));
        return;
      }

      void ringPhones(callId);

      const nextStatuses = { ...statuses, [member.uid]: 'calling' as const };
      setState({
        members,
        currentIndex: index,
        currentCallId: callId,
        queueSessionId,
        statuses: nextStatuses,
        isActive: true,
        isComplete: false,
        startedAt,
        callType,
        ringSecondsLeft: FAMILY_CALL_RING_TIMEOUT_SECONDS,
        groupId,
      });
    },
    [callType, callerName, callerUid, groupId]
  );

  const startQueue = useCallback(
    async (allMembers: FamilyMember[]) => {
      const ordered = orderMembersForQueue(allMembers, groupAdminUid, callerUid);
      if (ordered.length === 0) return;

      advancingRef.current = false;
      const startedAt = Date.now();
      const queueSessionId = `famqueue_${startedAt}_${callerUid}`;
      queueSessionIdRef.current = queueSessionId;
      const statuses = buildInitialStatuses(ordered);
      await beginCallAtIndex(ordered, 0, statuses, startedAt, queueSessionId);
    },
    [beginCallAtIndex, callerUid, groupAdminUid]
  );

  const advanceTo = useCallback(
    async (nextIndex: number, statuses: Record<string, CallQueueMemberStatus>) => {
      const { members, startedAt, queueSessionId } = stateRef.current;
      const sessionId = queueSessionId ?? queueSessionIdRef.current;
      if (!sessionId) return;

      if (nextIndex >= members.length) {
        setState((prev) => ({
          ...prev,
          currentIndex: members.length,
          currentCallId: null,
          statuses,
          isActive: false,
          isComplete: true,
          ringSecondsLeft: 0,
        }));
        return;
      }
      await beginCallAtIndex(members, nextIndex, statuses, startedAt ?? Date.now(), sessionId);
    },
    [beginCallAtIndex]
  );

  const finishCurrent = useCallback(
    async (result: CallQueueMemberStatus) => {
      if (advancingRef.current) return;
      const current = stateRef.current;
      if (!current.isActive || current.currentIndex < 0) return;

      const member = current.members[current.currentIndex];
      if (!member) return;

      advancingRef.current = true;
      const existing = current.statuses[member.uid];
      const finalStatus: CallQueueMemberStatus =
        existing === 'answered' && result !== 'skipped' ? 'answered' : result;

      const statuses = { ...current.statuses, [member.uid]: finalStatus };
      const endedAt = Date.now();
      await updateFirestoreSession(current.currentCallId, {
        status: toSessionStatus(finalStatus),
        endedAt,
      });

      try {
        await advanceTo(current.currentIndex + 1, statuses);
      } finally {
        advancingRef.current = false;
      }
    },
    [advanceTo, updateFirestoreSession]
  );

  const markAnswered = useCallback(async () => {
    const current = stateRef.current;
    if (!current.isActive || current.currentIndex < 0) return;
    const member = current.members[current.currentIndex];
    if (!member || current.statuses[member.uid] !== 'calling') return;

    setState((prev) => ({
      ...prev,
      statuses: { ...prev.statuses, [member.uid]: 'answered' },
      ringSecondsLeft: 0,
    }));
    await updateFirestoreSession(current.currentCallId, {
      status: 'active',
      answeredAt: Date.now(),
    });
  }, [updateFirestoreSession]);

  const skipCurrent = useCallback(async () => {
    await finishCurrent('skipped');
  }, [finishCurrent]);

  const completeNoAnswer = useCallback(async () => {
    await finishCurrent('no_answer');
  }, [finishCurrent]);

  const endCurrentCall = useCallback(async () => {
    const current = stateRef.current;
    if (!current.isActive || current.currentIndex < 0) return;
    const member = current.members[current.currentIndex];
    if (!member) return;

    const status = current.statuses[member.uid];
    if (status === 'answered') {
      await finishCurrent('answered');
      return;
    }
    await finishCurrent('skipped');
  }, [finishCurrent]);

  const advanceAfterCallEnded = useCallback(async () => {
    const current = stateRef.current;
    if (!current.isActive || current.currentIndex < 0) return;
    const member = current.members[current.currentIndex];
    if (!member) return;
    if (current.statuses[member.uid] !== 'answered') return;
    await finishCurrent('answered');
  }, [finishCurrent]);

  const endEntireQueue = useCallback(async () => {
    const current = stateRef.current;
    const member = current.members[current.currentIndex];
    const currentStatus = member ? current.statuses[member.uid] : 'skipped';

    if (current.currentCallId) {
      await updateFirestoreSession(current.currentCallId, {
        status: currentStatus === 'answered' ? 'ended' : 'skipped',
        endedAt: Date.now(),
      });
    }

    const statuses = { ...current.statuses };
    current.members.forEach((m, index) => {
      if (
        index >= current.currentIndex &&
        (statuses[m.uid] === 'waiting' || statuses[m.uid] === 'calling')
      ) {
        statuses[m.uid] = 'skipped';
      }
    });

    advancingRef.current = false;
    setState((prev) => ({
      ...prev,
      statuses,
      currentCallId: null,
      isActive: false,
      isComplete: true,
      ringSecondsLeft: 0,
    }));
  }, [updateFirestoreSession]);

  const reset = useCallback(() => {
    advancingRef.current = false;
    queueSessionIdRef.current = null;
    setState({ ...IDLE_STATE, callType, groupId });
  }, [callType, groupId]);

  useEffect(() => {
    if (!state.isActive || state.currentIndex < 0 || !state.currentCallId) return;
    const member = state.members[state.currentIndex];
    if (!member || state.statuses[member.uid] !== 'calling') return;

    const interval = window.setInterval(() => {
      setState((prev) => {
        const currentMember = prev.members[prev.currentIndex];
        if (!currentMember || prev.statuses[currentMember.uid] !== 'calling') {
          return prev;
        }
        if (prev.ringSecondsLeft <= 1) {
          return { ...prev, ringSecondsLeft: 0 };
        }
        return { ...prev, ringSecondsLeft: prev.ringSecondsLeft - 1 };
      });
    }, 1000);

    return () => window.clearInterval(interval);
  }, [state.isActive, state.currentIndex, state.currentCallId, state.statuses, state.members]);

  const currentMember =
    state.currentIndex >= 0 && state.currentIndex < state.members.length
      ? state.members[state.currentIndex]
      : null;

  const answeredCount = Object.values(state.statuses).filter((s) => s === 'answered').length;
  const skippedCount = Object.values(state.statuses).filter(
    (s) => s === 'skipped' || s === 'no_answer'
  ).length;

  return {
    ...state,
    currentMember,
    answeredCount,
    skippedCount,
    startQueue,
    markAnswered,
    skipCurrent,
    endCurrentCall,
    endEntireQueue,
    completeNoAnswer,
    advanceAfterCallEnded,
    reset,
  };
}
