'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { doc, onSnapshot, setDoc, updateDoc } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import {
  FAMILY_CALL_RING_TIMEOUT_SECONDS,
  MAX_FAMILY_CALL_QUEUE_SIZE,
  MAX_ON_VIDEO_CALL,
  MAX_ON_VOICE_CALL,
  getFamilyMemberRole,
} from '../constants';
import { RELATIONSHIP_ORDER, relationshipCategory } from '../relationships';
import { CallPerson, GroupCall } from '../groupCall';
import { QuickReply, readCallReply } from '../quickReply';
import { ringPhones } from '../ringPhones';
import { registerCallParticipants, updateCallStatus } from '../useWebRTC';
import { CallSessionStatus, CallType, FamilyMember } from '../types';

/**
 * `answered`: on the call now. `left`: was on it and hung up. `failed`:
 * answered, but the two devices couldn't reach each other. `coming` and
 * `later`: declined with that quick reply.
 */
export type CallQueueMemberStatus =
  'waiting' | 'calling' | 'answered' | 'left' | 'failed' | 'skipped' | 'no_answer' | QuickReply;

export interface CallQueueState {
  members: FamilyMember[];
  statuses: Record<string, CallQueueMemberStatus>;
  /** Who is being called, or was called last. */
  currentIndex: number;
  /** Who answered, also if they hung up since. */
  answeredUids: string[];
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
  /** Whose phone is ringing. */
  ringingMember: FamilyMember | null;
  onCallCount: number;
  /** The most people there can be, with the caller. */
  limit: number;
  isFull: boolean;
  hasNext: boolean;
  /** Everyone who is connected or connecting. */
  people: CallPerson[];
  localStream: MediaStream;
  cameraOn: boolean;
  /** Turns the camera on or off. Rejects if it can't start. */
  setCameraOn: (on: boolean) => Promise<void>;
  switchCamera: () => Promise<void>;
  /** Calls everyone in turn. Whoever answers joins the same conversation. */
  startQueue: (members: FamilyMember[]) => void;
  /** Calls someone from the list now, out of turn or again. */
  callNow: (uid: string) => void;
  /** Ends the call for one person. The others carry on. */
  endPerson: (uid: string) => void;
  /** Rings nobody else. People on the call carry on talking. */
  stopCalling: () => void;
  /** Hangs up for everyone. */
  endCall: () => void;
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
        return relationshipCategory(m.relationship) === rel && role !== 'admin';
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
        return relationshipCategory(m.relationship) === rel && role !== 'admin';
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
  answeredUids: [],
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

const replaceStatus = (
  statuses: Record<string, CallQueueMemberStatus>,
  from: CallQueueMemberStatus[],
  to: CallQueueMemberStatus
) =>
  Object.fromEntries(Object.entries(statuses).map(([uid, s]) => [uid, from.includes(s) ? to : s]));

const countOnCall = ({ statuses }: CallQueueState) =>
  Object.values(statuses).filter((s) => s === 'answered').length;

/** Next down the list. After the end come the people the caller jumped over. */
function nextWaiting({ members, statuses, currentIndex }: CallQueueState): number | null {
  for (let step = 0; step < members.length; step += 1) {
    const index = (currentIndex + step) % members.length;
    if (statuses[members[index].uid] === 'waiting') return index;
  }
  return null;
}

type Unanswered = 'skipped' | 'no_answer';

/**
 * A family call: people are called one after another, and everyone who answers
 * joins the same conversation.
 *
 * @param media the caller's microphone, and camera for a video call. This hook
 *   stops it when the call ends.
 */
export function useCallQueue(
  { groupId, groupAdminUid, callerUid, callerName, callType }: UseCallQueueOptions,
  media: MediaStream
): UseCallQueueReturn {
  const [state, setState] = useState<CallQueueState>(IDLE_STATE);
  /** The newest state, for work that finishes between two renders. */
  const latest = useRef(state);
  const queueSessionId = useRef('');
  /** The phone that rings. */
  const ringing = useRef<{ callId: string; unsubscribe: () => void } | null>(null);
  /** Everyone on the call, by uid. */
  const onCall = useRef(new Map<string, { callId: string; unsubscribe: () => void }>());
  const group = useRef<GroupCall | null>(null);
  const [people, setPeople] = useState<CallPerson[]>([]);
  /** Gives up on the phone that rings. */
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  /** Counts the moves down the list, so late work can tell it is too late. */
  const turn = useRef(0);

  const [localStream, setLocalStream] = useState(media);
  const [cameraOn, setCameraOnState] = useState(media.getVideoTracks().length > 0);
  const facing = useRef<'user' | 'environment'>('user');
  const cameraChanging = useRef(false);

  const limit = callType === 'video' ? MAX_ON_VIDEO_CALL : MAX_ON_VOICE_CALL;

  const update = useCallback((patch: Partial<CallQueueState>) => {
    latest.current = { ...latest.current, ...patch };
    setState(latest.current);
  }, []);

  /** Stops the phone that rings, before the next step. */
  const leaveRinging = useCallback((result: Unanswered) => {
    turn.current += 1;
    if (timer.current) clearTimeout(timer.current);
    if (ringing.current) {
      ringing.current.unsubscribe();
      void closeCall(ringing.current.callId, result);
      ringing.current = null;
    }
  }, []);

  const hangUp = useCallback(() => {
    leaveRinging('skipped');
    onCall.current.forEach(({ callId, unsubscribe }) => {
      unsubscribe();
      void closeCall(callId, 'ended');
    });
    onCall.current.clear();
    group.current?.close();
    group.current = null;
  }, [leaveRinging]);

  const finish = useCallback(
    (result: Unanswered = 'skipped') => {
      leaveRinging(result);
      hangUp();
      media.getTracks().forEach((track) => track.stop());
      setPeople([]);
      update({
        statuses: replaceStatus(latest.current.statuses, ['calling'], result),
        isActive: false,
        isComplete: true,
      });
    },
    [hangUp, leaveRinging, media, update]
  );

  // Leaving the page must not leave the family's phones ringing.
  useEffect(() => hangUp, [hangUp]);

  const removePerson = useCallback(
    (uid: string, status: 'left' | 'failed') => {
      const person = onCall.current.get(uid);
      if (!person) return;
      onCall.current.delete(uid);
      person.unsubscribe();
      group.current?.remove(uid);
      update({ statuses: { ...latest.current.statuses, [uid]: status } });
      // Nobody left to talk to, and no phone ringing.
      const isRinging = Object.values(latest.current.statuses).includes('calling');
      if (onCall.current.size === 0 && !isRinging) finish();
    },
    [finish, update]
  );

  const drop = useCallback(
    (uid: string, status: 'left' | 'failed') => {
      const person = onCall.current.get(uid);
      if (!person) return;
      void closeCall(person.callId, 'ended');
      removePerson(uid, status);
    },
    [removePerson]
  );

  useEffect(() => {
    people.filter((p) => p.state === 'failed').forEach((p) => drop(p.uid, 'failed'));
  }, [people, drop]);

  const callPerson = useCallback(
    async (index: number, left: Unanswered) => {
      leaveRinging(left);
      const thisTurn = turn.current;
      const { members, statuses } = latest.current;
      const member = members[index];
      update({
        currentIndex: index,
        statuses: { ...replaceStatus(statuses, ['calling'], left), [member.uid]: 'calling' },
      });

      /** Goes on to the next person, if there is one and there is room. */
      const moveOn = (result: Unanswered) => {
        if (turn.current !== thisTurn) return;
        const next = nextWaiting(latest.current);
        if (next !== null && countOnCall(latest.current) + 1 < limit) {
          void callPerson(next, result);
          return;
        }
        leaveRinging(result);
        update({ statuses: replaceStatus(latest.current.statuses, ['calling'], result) });
        if (onCall.current.size === 0) finish(result);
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
      let isOnCall = false;
      const unsubscribe = onSnapshot(
        doc(getDb(), 'callSessions', callId),
        (snap) => {
          const status = snap.data()?.status as CallSessionStatus | undefined;
          if (!status || status === 'ringing') return;
          if (isOnCall) {
            if (status !== 'active') removePerson(member.uid, 'left');
            return;
          }
          if (turn.current !== thisTurn) return;
          ringing.current = null;
          if (status !== 'active') {
            unsubscribe();
            moveOn('skipped');
            void readCallReply(callId).then((reply) => {
              // They may have been called again since.
              if (reply && latest.current.statuses[member.uid] === 'skipped') {
                update({ statuses: { ...latest.current.statuses, [member.uid]: reply } });
              }
            });
            return;
          }
          isOnCall = true;
          onCall.current.set(member.uid, { callId, unsubscribe });
          group.current ??= new GroupCall(
            callerUid,
            media,
            media.getVideoTracks()[0] ?? null,
            setPeople,
            callType === 'video'
          );
          group.current.add({ callId, uid: member.uid, name: member.displayName });
          update({
            answeredUids: Array.from(new Set([...latest.current.answeredUids, member.uid])),
            statuses: { ...latest.current.statuses, [member.uid]: 'answered' },
          });
          moveOn('skipped');
        },
        (error) => console.error('[call] session listener failed:', error)
      );
      ringing.current = { callId, unsubscribe };
      void ringPhones(callId);
    },
    [
      callType,
      callerName,
      callerUid,
      finish,
      groupId,
      leaveRinging,
      limit,
      media,
      removePerson,
      update,
    ]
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
      const { members, statuses, isActive } = latest.current;
      const index = members.findIndex((m) => m.uid === uid);
      if (index < 0 || !isActive || countOnCall(latest.current) + 1 >= limit) return;
      if (statuses[uid] === 'calling' || statuses[uid] === 'answered') return;
      void callPerson(index, 'skipped');
    },
    [callPerson, limit]
  );

  const stopCalling = useCallback(() => {
    if (onCall.current.size === 0) {
      finish();
      return;
    }
    leaveRinging('skipped');
    update({
      statuses: replaceStatus(latest.current.statuses, ['calling', 'waiting'], 'skipped'),
    });
  }, [finish, leaveRinging, update]);

  const endPerson = useCallback(
    (uid: string) => {
      if (latest.current.statuses[uid] !== 'calling') {
        drop(uid, 'left');
        return;
      }
      const next = nextWaiting(latest.current);
      if (next !== null) {
        void callPerson(next, 'skipped');
        return;
      }
      leaveRinging('skipped');
      update({ statuses: { ...latest.current.statuses, [uid]: 'skipped' } });
      if (onCall.current.size === 0) finish();
    },
    [callPerson, drop, finish, leaveRinging, update]
  );

  const changeCamera = useCallback(
    async (facingMode: 'user' | 'environment' | null) => {
      if (cameraChanging.current) return;
      cameraChanging.current = true;
      try {
        let track: MediaStreamTrack | null = null;
        if (facingMode) {
          const fresh = await navigator.mediaDevices.getUserMedia({
            audio: false,
            video: { facingMode },
          });
          track = fresh.getVideoTracks()[0];
          facing.current = facingMode;
        }
        if (!latest.current.isActive) {
          // The call ended while the camera was starting.
          track?.stop();
          return;
        }
        media.getVideoTracks().forEach((old) => {
          media.removeTrack(old);
          old.stop();
        });
        if (track) media.addTrack(track);
        setLocalStream(new MediaStream(media.getTracks()));
        setCameraOnState(track !== null);
        await group.current?.setCamera(track);
      } finally {
        cameraChanging.current = false;
      }
    },
    [media]
  );

  const setCameraOn = useCallback(
    (on: boolean) => changeCamera(on ? 'user' : null),
    [changeCamera]
  );
  const switchCamera = useCallback(
    () => changeCamera(facing.current === 'user' ? 'environment' : 'user'),
    [changeCamera]
  );

  const onCallCount = countOnCall(state);
  const isFull = onCallCount + 1 >= limit;
  return {
    ...state,
    ringingMember: state.members.find((m) => state.statuses[m.uid] === 'calling') ?? null,
    onCallCount,
    limit,
    isFull,
    hasNext: !isFull && nextWaiting(state) !== null,
    people,
    localStream,
    cameraOn,
    setCameraOn,
    switchCamera,
    startQueue,
    callNow,
    endPerson,
    stopCalling,
    endCall: () => finish(),
  };
}
