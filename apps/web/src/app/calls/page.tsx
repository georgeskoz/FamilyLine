'use client';

import { useState, useEffect, useMemo } from 'react';
import Link from 'next/link';
import { Phone, Video, ChevronDown, ChevronUp } from 'lucide-react';
import {
  collection,
  query,
  where,
  orderBy,
  onSnapshot,
  limit,
  doc,
  setDoc,
} from 'firebase/firestore';
import {
  getDb,
  registerCallParticipants,
  ringPhones,
  CallSession,
  formatRelativeTime,
  useFamilyGroups,
  useFamilyMembers,
  FamilyMember,
  endCallSession,
  quickReplyFrom,
  readCallReply,
  updateCallSession,
  CALL_RING_TIMEOUT_MS,
  useWebRTC,
} from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';
import { CallOverlay } from '@/components/CallOverlay';
import { PersonCard } from '@/components/ContactList';
import { Toast } from '@/components/Toast';
import { friendlyError } from '@/lib/friendlyError';

type HistoryEntry =
  | { kind: 'single'; call: CallSession }
  | {
      kind: 'family';
      queueSessionId: string;
      calls: CallSession[];
      startedAt: number;
      type: CallSession['type'];
      callerUid: string;
      callerName: string;
    };

function groupCallHistory(calls: CallSession[]): HistoryEntry[] {
  const familyMap = new Map<string, CallSession[]>();
  const singles: CallSession[] = [];

  for (const call of calls) {
    if (call.queueSessionId) {
      const list = familyMap.get(call.queueSessionId) ?? [];
      list.push(call);
      familyMap.set(call.queueSessionId, list);
    } else {
      singles.push(call);
    }
  }

  const entries: HistoryEntry[] = [
    ...singles.map((call) => ({ kind: 'single' as const, call })),
    ...Array.from(familyMap.entries()).map(([queueSessionId, groupCalls]) => {
      const sorted = [...groupCalls].sort((a, b) => a.startedAt - b.startedAt);
      return {
        kind: 'family' as const,
        queueSessionId,
        calls: sorted,
        startedAt: sorted[0]?.startedAt ?? 0,
        type: sorted[0]?.type ?? 'voice',
        callerUid: sorted[0]?.callerUid ?? '',
        callerName: sorted[0]?.callerName ?? 'Family',
      };
    }),
  ];

  entries.sort((a, b) => {
    const aTime = a.kind === 'single' ? a.call.startedAt : a.startedAt;
    const bTime = b.kind === 'single' ? b.call.startedAt : b.startedAt;
    return bTime - aTime;
  });

  return entries;
}

function FamilyCallHistoryCard({
  entry,
  currentUid,
}: {
  entry: Extract<HistoryEntry, { kind: 'family' }>;
  currentUid: string;
}) {
  const [expanded, setExpanded] = useState(false);
  const isOutgoing = entry.callerUid === currentUid;
  const answered = entry.calls.filter((c) => Boolean(c.answeredAt)).length;
  const Chevron = expanded ? ChevronUp : ChevronDown;

  return (
    <div className="rounded-xl border border-navy/10 bg-white">
      <button
        type="button"
        onClick={() => setExpanded(!expanded)}
        aria-expanded={expanded}
        className="flex min-h-touch w-full items-center gap-4 px-4 py-3 text-left"
      >
        <span className="flex-1">
          <span className="block font-semibold text-navy">
            {isOutgoing ? 'Call to everyone' : `${entry.callerName} called everyone`}
          </span>
          <span className="block text-sm text-navy/60">
            {answered === 0 ? 'No one answered' : `${answered} answered`} ·{' '}
            {formatRelativeTime(entry.startedAt)}
          </span>
        </span>
        <Chevron className="h-5 w-5 text-navy/40" />
      </button>

      {expanded && (
        <ul className="space-y-2 border-t border-navy/10 px-4 py-3">
          {entry.calls.map((call) => (
            <li key={call.id} className="flex justify-between gap-3 text-sm">
              <span className="font-medium text-navy">{call.receiverName ?? 'Family member'}</span>
              <span className="text-navy/60">{call.answeredAt ? 'Answered' : 'Didn’t answer'}</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function CallHistoryRow({
  call,
  currentUid,
  onCallBack,
}: {
  call: CallSession;
  currentUid: string;
  onCallBack?: () => void;
}) {
  const isOutgoing = call.callerUid === currentUid;
  const isOver = call.status !== 'ringing' && call.status !== 'active';
  const unanswered = !call.answeredAt && isOver;
  const missed = unanswered && !isOutgoing && call.status === 'no_answer';
  const name = (isOutgoing ? call.receiverName : call.callerName) || 'Family member';
  const Icon = call.type === 'video' ? Video : Phone;

  let what = isOutgoing ? 'You called' : 'They called';
  if (missed) what = 'Missed call';
  else if (unanswered) what = isOutgoing ? 'They didn’t answer' : 'You didn’t answer';

  return (
    <div className="flex min-h-touch items-center gap-3 rounded-xl border border-navy/10 bg-white py-2 pl-4 pr-2">
      <div className="min-w-0 flex-1">
        <p className="truncate font-semibold text-navy">{name}</p>
        <p className={`text-sm ${missed ? 'text-red-700' : 'text-navy/60'}`}>
          {what} · {formatRelativeTime(call.startedAt)}
        </p>
      </div>
      {onCallBack && (
        <button
          type="button"
          onClick={onCallBack}
          aria-label={call.type === 'video' ? `Video call ${name}` : `Call ${name}`}
          className={`flex min-h-touch items-center gap-2 rounded-full px-3 font-semibold hover:bg-navy/5 ${
            call.type === 'video' ? 'text-blue-700' : 'text-green-700'
          }`}
        >
          <Icon className="h-5 w-5" />
          {call.type === 'video' ? 'Video' : 'Call'}
        </button>
      )}
    </div>
  );
}

export default function CallsPage() {
  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const { groups } = useFamilyGroups(firebaseUser?.uid, authReady);
  const [activeGroupId, setActiveGroupId] = useState('');
  const { members } = useFamilyMembers(activeGroupId);
  const [calls, setCalls] = useState<CallSession[]>([]);
  const [loading, setLoading] = useState(true);
  const [notice, setNotice] = useState('');
  const [activeCall, setActiveCall] = useState<{
    callId: string;
    type: 'voice' | 'video';
    participantName: string;
    participantPhotoURL?: string;
    isInitiator: boolean;
  } | null>(null);

  const webrtc = useWebRTC({
    callId: activeCall?.callId ?? '',
    uid: firebaseUser?.uid ?? '',
    isInitiator: activeCall?.isInitiator ?? false,
    callType: activeCall?.type ?? 'voice',
  });
  const { startCall, endCall, callStatus } = webrtc;

  useEffect(() => {
    if (groups.length > 0 && !activeGroupId) {
      setActiveGroupId(groups[0].id);
    }
  }, [groups, activeGroupId]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId) return;
    void startCall();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeCall?.callId]);

  const startPrivateCall = async (member: FamilyMember, type: 'voice' | 'video') => {
    if (!firebaseUser || !activeGroupId) return;
    const callId = `call_${Date.now()}_${firebaseUser.uid}`;
    try {
      await registerCallParticipants(callId, [firebaseUser.uid, member.uid]);
      await setDoc(doc(getDb(), 'callSessions', callId), {
        groupId: activeGroupId,
        callerUid: firebaseUser.uid,
        callerName: userProfile?.displayName ?? 'Unknown',
        receiverUid: member.uid,
        receiverName: member.displayName,
        receiverUids: [member.uid],
        type,
        status: 'ringing',
        startedAt: Date.now(),
        answeredAt: null,
        endedAt: null,
      });
      void ringPhones(callId);
    } catch (err) {
      console.error('[calls] could not start the call:', err);
      setNotice(friendlyError(err, 'The call didn’t start. Please try again.'));
      return;
    }
    setActiveCall({
      callId,
      type,
      participantName: member.displayName,
      participantPhotoURL: member.photoURL,
      isInitiator: true,
    });
  };

  const handleEndCall = () => {
    const callId = activeCall?.callId;
    endCall();
    setActiveCall(null);
    if (callId) void endCallSession(callId).catch(() => undefined);
  };

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId) return;
    const unsubscribe = onSnapshot(
      doc(getDb(), 'callSessions', activeCall.callId),
      (snap) => {
        const status = snap.data()?.status;
        if (status === 'skipped' || status === 'ended' || status === 'no_answer') {
          if (!snap.data()?.answeredAt) {
            const callId = activeCall.callId;
            const participantName = activeCall.participantName;
            setNotice(`${participantName} didn’t answer.`);
            // Asked for before endCall() clears the call away.
            void readCallReply(callId).then((reply) => {
              if (reply) setNotice(`${quickReplyFrom(participantName, reply)}.`);
            });
          }
          endCall();
          setActiveCall(null);
        }
      },
      (err) => {
        console.error('[calls] active call listener failed:', err);
      }
    );
    return unsubscribe;
  }, [activeCall?.callId, activeCall?.isInitiator, activeCall?.participantName, endCall]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId || callStatus !== 'ringing') return;
    const timer = window.setTimeout(() => {
      setNotice(`${activeCall.participantName} didn’t answer.`);
      void endCallSession(activeCall.callId, 'no_answer').catch(() => undefined);
      endCall();
      setActiveCall(null);
    }, CALL_RING_TIMEOUT_MS);
    return () => window.clearTimeout(timer);
  }, [
    activeCall?.callId,
    activeCall?.isInitiator,
    activeCall?.participantName,
    callStatus,
    endCall,
  ]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId || callStatus !== 'active') return;
    void updateCallSession(activeCall.callId, {
      status: 'active',
      answeredAt: Date.now(),
    }).catch(() => undefined);
  }, [activeCall?.callId, activeCall?.isInitiator, callStatus]);

  useEffect(() => {
    if (!activeGroupId) {
      setCalls([]);
      setLoading(false);
      return;
    }

    const q = query(
      collection(getDb(), 'callSessions'),
      where('groupId', '==', activeGroupId),
      orderBy('startedAt', 'desc'),
      limit(100)
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        setCalls(
          snapshot.docs.map((docSnap) => ({
            id: docSnap.id,
            ...docSnap.data(),
          })) as CallSession[]
        );
        setLoading(false);
      },
      (err) => {
        console.error('[calls] history listener failed:', err);
        setCalls([]);
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [activeGroupId]);

  const otherMembers = members.filter((m) => m.uid !== firebaseUser?.uid);
  const entries = useMemo(
    // The list holds the whole family's calls; show only the ones they were in.
    () =>
      groupCallHistory(
        calls.filter(
          (c) => c.callerUid === firebaseUser?.uid || c.receiverUid === firebaseUser?.uid
        )
      ),
    [calls, firebaseUser?.uid]
  );

  return (
    <AuthGuard>
      <AppShell hideHeader>
        {activeCall && (
          <CallOverlay
            call={webrtc}
            participantName={activeCall.participantName}
            participantPhotoURL={activeCall.participantPhotoURL}
            onEndCall={handleEndCall}
          />
        )}

        <Toast
          message={notice}
          open={Boolean(notice)}
          onClose={() => setNotice('')}
          durationMs={6000}
          tone="info"
        />

        <h1 className="mb-4 text-2xl font-bold text-navy">Calls</h1>

        {groups.length > 1 && (
          <select
            aria-label="Which family"
            value={activeGroupId}
            onChange={(e) => setActiveGroupId(e.target.value)}
            className="input-field mb-4"
          >
            {groups.map((g) => (
              <option key={g.id} value={g.id}>
                {g.name}
              </option>
            ))}
          </select>
        )}

        <section className="mb-8 space-y-2">
          {otherMembers.length === 0 ? (
            <div className="card text-center">
              <p className="text-navy/70">
                {groups.length === 0
                  ? 'Join or start a family first, then you can call them here.'
                  : 'It’s just you so far. When your family joins, you can call them here.'}
              </p>
              <Link href="/" className="btn-secondary mt-4">
                Go to Home
              </Link>
            </div>
          ) : (
            <>
              {otherMembers.map((member) => (
                <PersonCard
                  key={member.id}
                  member={member}
                  onCall={(person, type) => void startPrivateCall(person, type)}
                />
              ))}
              <p className="pt-1 text-center text-sm text-navy/60">
                Calls are free and go over the internet, not your phone plan’s minutes.
              </p>
            </>
          )}
        </section>

        <h2 className="mb-3 text-lg font-bold text-navy">Recent calls</h2>

        {loading ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-brand" />
          </div>
        ) : entries.length === 0 ? (
          <p className="card text-center text-navy/70">No calls yet.</p>
        ) : (
          <div className="space-y-2">
            {entries.map((entry) => {
              if (entry.kind === 'family') {
                return (
                  <FamilyCallHistoryCard
                    key={entry.queueSessionId}
                    entry={entry}
                    currentUid={firebaseUser?.uid ?? ''}
                  />
                );
              }
              const { call } = entry;
              const peer = otherMembers.find(
                (m) => m.uid === call.callerUid || m.uid === call.receiverUid
              );
              return (
                <CallHistoryRow
                  key={call.id}
                  call={call}
                  currentUid={firebaseUser?.uid ?? ''}
                  onCallBack={peer ? () => void startPrivateCall(peer, call.type) : undefined}
                />
              );
            })}
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}
