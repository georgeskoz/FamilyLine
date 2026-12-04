'use client';

import { useState, useEffect, useMemo } from 'react';
import Link from 'next/link';
import {
  Phone,
  Video,
  PhoneIncoming,
  PhoneOutgoing,
  ChevronDown,
  ChevronUp,
  Users,
  Pin,
} from 'lucide-react';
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
  CallSession,
  formatRelativeTime,
  formatDuration,
  useFamilyGroups,
  useFamilyMembers,
  FamilyMember,
  endCallSession,
  updateCallSession,
  CALL_RING_TIMEOUT_MS,
  useWebRTC,
} from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';
import { Avatar } from '@/components/Avatar';
import { CallOverlay } from '@/components/CallOverlay';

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

const DIAL_KEYS = [
  ['1', ''],
  ['2', 'ABC'],
  ['3', 'DEF'],
  ['4', 'GHI'],
  ['5', 'JKL'],
  ['6', 'MNO'],
  ['7', 'PQRS'],
  ['8', 'TUV'],
  ['9', 'WXYZ'],
  ['*', ''],
  ['0', '+'],
  ['#', ''],
];

function pinnedKey(uid: string) {
  return `familyline_pinned_${uid}`;
}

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

function statusLabel(status: CallSession['status']): string {
  if (status === 'no_answer') return 'No answer';
  if (status === 'skipped') return 'Skipped';
  if (status === 'active') return 'Active';
  if (status === 'ringing') return 'Ringing';
  return 'Ended';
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
  const reached = entry.calls.filter(
    (c) => Boolean(c.answeredAt) || c.status === 'active'
  ).length;
  const skipped = entry.calls.filter(
    (c) => c.status === 'skipped' || c.status === 'no_answer'
  ).length;

  const start = Math.min(...entry.calls.map((c) => c.startedAt));
  const end = Math.max(...entry.calls.map((c) => c.endedAt ?? c.startedAt));
  const durationSec = Math.max(0, Math.round((end - start) / 1000));

  const Icon = entry.type === 'video' ? Video : Phone;
  const DirectionIcon = isOutgoing ? PhoneOutgoing : PhoneIncoming;

  return (
    <div className="rounded-xl border border-navy/10 bg-white">
      <button
        type="button"
        onClick={() => setExpanded(!expanded)}
        className="flex w-full min-h-touch items-center gap-4 px-4 py-3 text-left"
      >
        <div className="flex h-11 w-11 items-center justify-center rounded-full bg-accent/15 text-accent">
          <Users className="h-5 w-5" />
        </div>
        <div className="flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <p className="font-medium text-navy">
              {isOutgoing ? 'Family Call' : `Family Call from ${entry.callerName}`}
            </p>
            <span className="rounded-full bg-accent/15 px-2 py-0.5 text-xs font-semibold text-accent">
              Family Call
            </span>
          </div>
          <p className="text-sm text-navy/50">
            {reached} reached · {skipped} skipped · {formatDuration(durationSec)} ·{' '}
            {formatRelativeTime(entry.startedAt)}
          </p>
        </div>
        <DirectionIcon className={`h-5 w-5 ${isOutgoing ? 'text-accent' : 'text-navy/40'}`} />
        {expanded ? (
          <ChevronUp className="h-5 w-5 text-navy/40" />
        ) : (
          <ChevronDown className="h-5 w-5 text-navy/40" />
        )}
      </button>

      {expanded && (
        <ul className="space-y-2 border-t border-navy/10 px-4 py-3">
          {entry.calls.map((call) => {
            const missedForMe =
              call.receiverUid === currentUid &&
              (call.status === 'no_answer' || call.status === 'skipped');
            return (
              <li
                key={call.id}
                className="flex items-center gap-3 rounded-lg bg-surface px-3 py-2 text-sm"
              >
                <Icon className="h-4 w-4 text-navy/40" />
                <div className="min-w-0 flex-1">
                  <p className="font-medium text-navy">
                    {call.receiverName ?? 'Member'}
                    {missedForMe ? ' · Missed' : ''}
                  </p>
                  <p className="text-xs text-navy/50">{statusLabel(call.status)}</p>
                </div>
              </li>
            );
          })}
        </ul>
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
  const [dialDigits, setDialDigits] = useState('');
  const [pinnedIds, setPinnedIds] = useState<string[]>([]);
  const [activeCall, setActiveCall] = useState<{
    callId: string;
    type: 'voice' | 'video';
    participantName: string;
    participantPhotoURL?: string;
    isInitiator: boolean;
  } | null>(null);

  const {
    startCall,
    endCall,
    switchCamera,
    localStream,
    remoteStream,
    callStatus,
  } = useWebRTC({
    callId: activeCall?.callId ?? '',
    uid: firebaseUser?.uid ?? '',
    isInitiator: activeCall?.isInitiator ?? false,
    callType: activeCall?.type ?? 'voice',
  });

  useEffect(() => {
    if (groups.length > 0 && !activeGroupId) {
      setActiveGroupId(groups[0].id);
    }
  }, [groups, activeGroupId]);

  useEffect(() => {
    if (!firebaseUser?.uid) return;
    try {
      const stored = localStorage.getItem(pinnedKey(firebaseUser.uid));
      if (stored) setPinnedIds(JSON.parse(stored) as string[]);
    } catch {
      setPinnedIds([]);
    }
  }, [firebaseUser?.uid]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId) return;
    void startCall();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeCall?.callId]);

  const startPrivateCall = async (member: FamilyMember, type: 'voice' | 'video') => {
    if (!firebaseUser || !activeGroupId) return;
    const callId = `call_${Date.now()}_${firebaseUser.uid}`;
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
          endCall();
          setActiveCall(null);
        }
      },
      (err) => {
        console.error('[calls] active call listener failed:', err);
      }
    );
    return unsubscribe;
  }, [activeCall?.callId, activeCall?.isInitiator, endCall]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId || callStatus !== 'ringing') return;
    const timer = window.setTimeout(() => {
      void endCallSession(activeCall.callId, 'no_answer').catch(() => undefined);
      endCall();
      setActiveCall(null);
    }, CALL_RING_TIMEOUT_MS);
    return () => window.clearTimeout(timer);
  }, [activeCall?.callId, activeCall?.isInitiator, callStatus, endCall]);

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
  const pinnedMembers = useMemo(() => {
    const pinned = otherMembers.filter((m) => pinnedIds.includes(m.uid));
    if (pinned.length > 0) return pinned.slice(0, 4);
    return otherMembers.slice(0, 4);
  }, [otherMembers, pinnedIds]);

  const entries = useMemo(() => groupCallHistory(calls), [calls]);

  return (
    <AuthGuard>
      <AppShell hideHeader>
        {activeCall && (
          <CallOverlay
            localStream={localStream}
            remoteStream={remoteStream}
            callStatus={callStatus}
            callType={activeCall.type}
            participantName={activeCall.participantName}
            participantPhotoURL={activeCall.participantPhotoURL}
            onEndCall={handleEndCall}
            onFlipCamera={() => void switchCamera()}
          />
        )}

        <section className="mb-6">
          <div className="mb-3 flex items-center justify-between">
            <h2 className="font-bold text-navy">Pinned Family</h2>
            <Link href="/" className="text-sm font-semibold text-brand">
              Edit
            </Link>
          </div>
          <div className="flex justify-around gap-2">
            {pinnedMembers.length === 0 ? (
              <p className="text-sm text-navy/50">Add family members on Home to pin them here.</p>
            ) : (
              pinnedMembers.map((member) => (
                <div key={member.uid} className="flex flex-col items-center gap-2">
                  <button
                    type="button"
                    onClick={() => startPrivateCall(member, 'voice')}
                    className="relative rounded-full ring-2 ring-amber-400/80 ring-offset-2"
                  >
                    <Avatar
                      name={member.displayName}
                      photoURL={member.photoURL}
                      size="lg"
                      className="bg-brand/10 text-brand"
                    />
                    <Pin className="absolute -right-1 -top-1 h-4 w-4 text-amber-600" />
                  </button>
                  <span className="max-w-[4.5rem] truncate text-xs font-medium text-navy">
                    {member.displayName.split(' ')[0]}
                  </span>
                  <div className="flex gap-1">
                    <button
                      type="button"
                      onClick={() => startPrivateCall(member, 'voice')}
                      className="rounded-full bg-brand/10 p-1.5 text-brand"
                      aria-label={`Voice call ${member.displayName}`}
                    >
                      <Phone className="h-3.5 w-3.5" />
                    </button>
                    <button
                      type="button"
                      onClick={() => startPrivateCall(member, 'video')}
                      className="rounded-full bg-brand/10 p-1.5 text-brand"
                      aria-label={`Video call ${member.displayName}`}
                    >
                      <Video className="h-3.5 w-3.5" />
                    </button>
                  </div>
                </div>
              ))
            )}
          </div>
        </section>

        <section className="mb-8">
          <p className="mb-2 text-center text-sm text-navy/60">
            FamilyLine calls stay in the app over Wi‑Fi or data. They do not dial the phone network or use minutes.
          </p>
          <div className="mb-4 min-h-[3rem] rounded-2xl bg-white px-4 py-3 text-center text-2xl font-light tracking-widest text-navy shadow-sm">
            {dialDigits || '\u00A0'}
          </div>
          <div className="grid grid-cols-3 gap-3">
            {DIAL_KEYS.map(([digit, letters]) => (
              <button
                key={digit}
                type="button"
                onClick={() => setDialDigits((d) => (d.length < 15 ? d + digit : d))}
                className="flex min-h-[4rem] flex-col items-center justify-center rounded-2xl bg-white shadow-sm transition active:bg-surface"
              >
                <span className="text-2xl font-semibold text-navy">{digit}</span>
                {letters && (
                  <span className="text-[10px] font-bold tracking-wider text-navy/40">
                    {letters}
                  </span>
                )}
              </button>
            ))}
          </div>
          {dialDigits && (
            <button
              type="button"
              onClick={() => setDialDigits('')}
              className="mt-3 w-full text-center text-sm text-brand"
            >
              Clear
            </button>
          )}
        </section>

        <h2 className="mb-3 text-lg font-bold text-navy">Recent Calls</h2>

        {groups.length > 1 && (
          <select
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

        {loading ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-brand" />
          </div>
        ) : entries.length === 0 ? (
          <div className="card py-10 text-center">
            <Phone className="mx-auto mb-3 h-12 w-12 text-navy/20" />
            <p className="text-navy/60">No calls yet. Tap a pinned contact to start!</p>
          </div>
        ) : (
          <div className="space-y-3">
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

              const call = entry.call;
              const isOutgoing = call.callerUid === firebaseUser?.uid;
              const Icon = call.type === 'video' ? Video : Phone;
              const DirectionIcon = isOutgoing ? PhoneOutgoing : PhoneIncoming;
              const missed =
                !isOutgoing &&
                (call.status === 'no_answer' || call.status === 'skipped');

              return (
                <div
                  key={call.id}
                  className="flex min-h-touch items-center gap-4 rounded-xl border border-navy/10 bg-white px-4 py-3"
                >
                  <div
                    className={`flex h-11 w-11 items-center justify-center rounded-full ${
                      call.status === 'active'
                        ? 'bg-green-100 text-green-600'
                        : missed
                          ? 'bg-red-50 text-red-500'
                          : 'bg-navy/10 text-navy'
                    }`}
                  >
                    <Icon className="h-5 w-5" />
                  </div>
                  <div className="flex-1">
                    <p className="font-medium text-navy">
                      {isOutgoing
                        ? `Call to ${call.receiverName ?? 'Member'}`
                        : missed
                          ? `Missed call from ${call.callerName}`
                          : `Call from ${call.callerName}`}
                    </p>
                    <p className="text-sm text-navy/50">
                      {call.type === 'video' ? 'Video' : 'Voice'} · {statusLabel(call.status)} ·{' '}
                      {formatRelativeTime(call.startedAt)}
                    </p>
                  </div>
                  <DirectionIcon
                    className={`h-5 w-5 ${isOutgoing ? 'text-accent' : 'text-navy/40'}`}
                  />
                </div>
              );
            })}
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}
