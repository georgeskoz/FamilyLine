'use client';

import { useEffect, useRef, useState } from 'react';
import {
  CallType,
  CallQueueMemberStatus,
  FamilyMember,
  RELATIONSHIP_LABELS,
  useCallQueue,
  useWebRTC,
} from '@familyline/shared';
import {
  CheckCircle2,
  CircleDashed,
  Phone,
  PhoneOff,
  SkipForward,
  SwitchCamera,
  Timer,
  XCircle,
} from 'lucide-react';
import { Avatar } from '@/components/Avatar';
import { useCallOver } from '@/lib/useCallOver';

const STATUS_LABELS: Record<CallQueueMemberStatus, string> = {
  waiting: 'Waiting',
  calling: 'Calling...',
  answered: 'Connected',
  skipped: 'Skipped',
  no_answer: 'No answer',
};

interface FamilyCallQueueProps {
  members: FamilyMember[];
  groupId: string;
  groupAdminUid: string;
  callerUid: string;
  callerName: string;
  callType: CallType;
  onClose: () => void;
}

function QueueStatusIcon({ status }: { status: CallQueueMemberStatus }) {
  if (status === 'answered') {
    return <CheckCircle2 className="h-5 w-5 text-emerald-500" aria-label="Completed" />;
  }
  if (status === 'calling') {
    return <Phone className="h-5 w-5 animate-pulse text-accent" aria-label="Calling" />;
  }
  if (status === 'skipped' || status === 'no_answer') {
    return <XCircle className="h-5 w-5 text-navy/30" aria-label={STATUS_LABELS[status]} />;
  }
  return <CircleDashed className="h-5 w-5 text-navy/25" aria-label="Waiting" />;
}

export function FamilyCallQueue({
  members,
  groupId,
  groupAdminUid,
  callerUid,
  callerName,
  callType,
  onClose,
}: FamilyCallQueueProps) {
  const queue = useCallQueue({
    groupId,
    groupAdminUid,
    callerUid,
    callerName,
    callType,
  });
  const webrtc = useWebRTC({
    callId: queue.currentCallId ?? '',
    uid: callerUid,
    isInitiator: true,
    callType,
  });

  const startedRef = useRef(false);
  const handledTimeoutCallId = useRef<string | null>(null);
  const ignoreEndedCallId = useRef<string | null>(null);
  const localVideoRef = useRef<HTMLVideoElement>(null);
  const remoteVideoRef = useRef<HTMLVideoElement>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (startedRef.current) return;
    startedRef.current = true;
    void queue.startQueue(members);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (!queue.currentCallId) return;
    void webrtc.startCall();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [queue.currentCallId]);

  useEffect(() => {
    if (webrtc.callStatus === 'active') {
      void queue.markAnswered();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [webrtc.callStatus]);

  useEffect(() => {
    if (!queue.currentCallId || !queue.currentMember) return;
    if (webrtc.callStatus !== 'ended') return;
    if (ignoreEndedCallId.current === queue.currentCallId) return;

    const status = queue.statuses[queue.currentMember.uid];
    if (status === 'answered' && queue.isActive) {
      ignoreEndedCallId.current = queue.currentCallId;
      void queue.advanceAfterCallEnded();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [webrtc.callStatus, queue.currentCallId, queue.statuses, queue.currentMember, queue.isActive]);

  useCallOver(queue.currentCallId, () => {
    if (!queue.currentCallId || !queue.currentMember) return;
    if (ignoreEndedCallId.current === queue.currentCallId) return;
    const answered = queue.statuses[queue.currentMember.uid] === 'answered';
    ignoreEndedCallId.current = queue.currentCallId;
    webrtc.endCall();
    void (answered ? queue.advanceAfterCallEnded() : queue.skipCurrent());
  });

  useEffect(() => {
    if (!queue.currentCallId || !queue.currentMember) return;
    if (queue.ringSecondsLeft > 0) return;
    if (queue.statuses[queue.currentMember.uid] !== 'calling') return;
    if (handledTimeoutCallId.current === queue.currentCallId) return;

    handledTimeoutCallId.current = queue.currentCallId;
    ignoreEndedCallId.current = queue.currentCallId;
    webrtc.endCall();
    void queue.completeNoAnswer();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [queue.ringSecondsLeft, queue.currentCallId, queue.statuses, queue.currentMember]);

  useEffect(() => {
    if (localVideoRef.current && webrtc.localStream) {
      localVideoRef.current.srcObject = webrtc.localStream;
    }
  }, [webrtc.localStream]);

  useEffect(() => {
    if (remoteVideoRef.current && webrtc.remoteStream) {
      remoteVideoRef.current.srcObject = webrtc.remoteStream;
    }
  }, [webrtc.remoteStream]);

  const current = queue.currentMember;
  const currentStatus = current ? queue.statuses[current.uid] : null;
  const progressLabel =
    queue.members.length === 0
      ? 'Preparing...'
      : queue.isComplete
        ? `${queue.members.length} of ${queue.members.length} members`
        : `${Math.min(queue.currentIndex + 1, queue.members.length)} of ${queue.members.length} members`;

  const handleSkip = async () => {
    if (busy || !queue.currentCallId) return;
    setBusy(true);
    try {
      ignoreEndedCallId.current = queue.currentCallId;
      webrtc.endCall();
      await queue.skipCurrent();
    } finally {
      setBusy(false);
    }
  };

  const handleEndCurrent = async () => {
    if (busy || !queue.currentCallId || !current) return;
    setBusy(true);
    try {
      if (currentStatus === 'answered') {
        // Natural hang-up path advances via the ended effect
        webrtc.endCall();
        return;
      }
      ignoreEndedCallId.current = queue.currentCallId;
      webrtc.endCall();
      await queue.skipCurrent();
    } finally {
      setBusy(false);
    }
  };

  const handleEndQueue = async () => {
    if (busy) return;
    if (!window.confirm('End the entire family call queue? Remaining members will be skipped.')) {
      return;
    }
    setBusy(true);
    try {
      if (queue.currentCallId) {
        ignoreEndedCallId.current = queue.currentCallId;
      }
      webrtc.endCall();
      await queue.endEntireQueue();
    } finally {
      setBusy(false);
    }
  };

  const handleCloseSummary = () => {
    queue.reset();
    onClose();
  };

  if (queue.isComplete) {
    const answered = queue.members.filter((m) => queue.statuses[m.uid] === 'answered');
    const missed = queue.members.filter(
      (m) => queue.statuses[m.uid] === 'skipped' || queue.statuses[m.uid] === 'no_answer'
    );

    return (
      <div className="fixed inset-0 z-[100] flex flex-col bg-navy-dark text-white">
        <div className="flex flex-1 flex-col items-center justify-center px-6 py-10">
          <CheckCircle2 className="mb-4 h-14 w-14 text-emerald-400" />
          <h2 className="text-2xl font-bold">Family Call Complete</h2>
          <p className="mt-2 text-white/60">
            {answered.length} answered · {missed.length} skipped / no answer
          </p>

          <div className="mt-8 w-full max-w-md space-y-4">
            {answered.length > 0 && (
              <div>
                <p className="mb-2 text-sm font-semibold uppercase tracking-wide text-emerald-300/80">
                  Answered
                </p>
                <ul className="space-y-2">
                  {answered.map((m) => (
                    <li
                      key={m.uid}
                      className="flex items-center gap-3 rounded-xl bg-white/10 px-3 py-2"
                    >
                      <Avatar name={m.displayName} photoURL={m.photoURL} size="sm" />
                      <span>{m.displayName}</span>
                    </li>
                  ))}
                </ul>
              </div>
            )}
            {missed.length > 0 && (
              <div>
                <p className="mb-2 text-sm font-semibold uppercase tracking-wide text-white/40">
                  Skipped / No answer
                </p>
                <ul className="space-y-2">
                  {missed.map((m) => (
                    <li
                      key={m.uid}
                      className="flex items-center gap-3 rounded-xl bg-white/5 px-3 py-2 text-white/70"
                    >
                      <Avatar name={m.displayName} photoURL={m.photoURL} size="sm" />
                      <span className="flex-1">{m.displayName}</span>
                      <span className="text-xs text-white/40">
                        {STATUS_LABELS[queue.statuses[m.uid]]}
                      </span>
                    </li>
                  ))}
                </ul>
              </div>
            )}
          </div>
        </div>
        <div className="px-6 pb-10">
          <button type="button" onClick={handleCloseSummary} className="btn-primary w-full">
            Done
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="fixed inset-0 z-[100] flex flex-col bg-navy-dark text-white">
      <header className="border-b border-white/10 px-4 py-4 text-center">
        <p className="text-xs font-semibold uppercase tracking-wide text-white/50">
          Family Call in Progress
        </p>
        <p className="mt-1 text-lg font-semibold">{progressLabel}</p>
      </header>

      <div className="flex flex-1 flex-col overflow-y-auto px-4 py-6">
        <div className="mx-auto flex w-full max-w-md flex-col items-center text-center">
          {callType === 'video' && webrtc.remoteStream && currentStatus === 'answered' ? (
            <video
              ref={remoteVideoRef}
              autoPlay
              playsInline
              className="mb-4 h-48 w-full rounded-2xl object-cover"
            />
          ) : (
            <Avatar
              name={current?.displayName ?? '?'}
              photoURL={current?.photoURL}
              size="xl"
              className="mb-4 bg-accent/20 text-white"
            />
          )}

          <h2 className="text-2xl font-bold">{current?.displayName ?? 'Connecting...'}</h2>
          {current && (
            <p className="mt-1 text-sm text-white/50">
              {current.relationshipPending
                ? 'Pending relationship'
                : RELATIONSHIP_LABELS[current.relationship]}
            </p>
          )}

          <p className="mt-4 text-base font-medium text-accent">
            {currentStatus ? STATUS_LABELS[currentStatus] : 'Preparing...'}
          </p>

          {currentStatus === 'calling' && (
            <div className="mt-3 flex items-center gap-2 rounded-full bg-white/10 px-4 py-2 text-sm text-white/80">
              <Timer className="h-4 w-4" />
              {queue.ringSecondsLeft}s
            </div>
          )}

          {callType === 'video' && webrtc.localStream && (
            <video
              ref={localVideoRef}
              autoPlay
              playsInline
              muted
              className="mt-4 h-24 w-[4.5rem] rounded-xl object-cover"
            />
          )}

          <div className="mt-6 flex items-center justify-center gap-3">
            {callType === 'video' && (
              <button
                type="button"
                onClick={() => void webrtc.switchCamera()}
                className="flex min-h-touch items-center gap-2 rounded-full bg-white/15 px-5 py-3 font-semibold"
              >
                <SwitchCamera className="h-5 w-5" />
                Flip
              </button>
            )}
            <button
              type="button"
              onClick={handleEndCurrent}
              disabled={busy || !current}
              className="flex min-h-touch items-center gap-2 rounded-full bg-red-500 px-6 py-3 font-semibold hover:bg-red-600 disabled:opacity-50"
            >
              <PhoneOff className="h-5 w-5" />
              End Current Call
            </button>
          </div>
        </div>

        <div className="mx-auto mt-8 w-full max-w-md">
          <p className="mb-3 text-xs font-semibold uppercase tracking-wide text-white/40">Queue</p>
          <ul className="space-y-2">
            {queue.members.map((member, index) => {
              const status = queue.statuses[member.uid] ?? 'waiting';
              const isCurrent = index === queue.currentIndex && !queue.isComplete;
              return (
                <li
                  key={member.uid}
                  className={`flex items-center gap-3 rounded-xl px-3 py-2 ${
                    isCurrent ? 'bg-white/15' : 'bg-white/5'
                  }`}
                >
                  <QueueStatusIcon status={status} />
                  <Avatar name={member.displayName} photoURL={member.photoURL} size="sm" />
                  <div className="min-w-0 flex-1 text-left">
                    <p className="truncate font-medium">{member.displayName}</p>
                    <p className="truncate text-xs text-white/40">{STATUS_LABELS[status]}</p>
                  </div>
                </li>
              );
            })}
          </ul>
        </div>
      </div>

      <div className="flex gap-3 border-t border-white/10 px-4 py-4">
        <button
          type="button"
          onClick={handleSkip}
          disabled={busy || !current || currentStatus === 'answered'}
          className="btn-secondary flex flex-1 items-center justify-center gap-2 border-white/20 bg-white/10 text-white disabled:opacity-40"
        >
          <SkipForward className="h-5 w-5" />
          Skip Current
        </button>
        <button
          type="button"
          onClick={handleEndQueue}
          disabled={busy}
          className="flex flex-1 items-center justify-center gap-2 rounded-xl bg-red-500/90 px-4 py-3 font-semibold text-white hover:bg-red-500 disabled:opacity-40"
        >
          End Entire Queue
        </button>
      </div>
    </div>
  );
}
