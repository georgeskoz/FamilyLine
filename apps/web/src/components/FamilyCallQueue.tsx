'use client';

import { useEffect, useRef, useState } from 'react';
import {
  CallType,
  CallQueueMemberStatus,
  FamilyMember,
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
  XCircle,
} from 'lucide-react';
import { Avatar } from '@/components/Avatar';
import { CallControl } from '@/components/CallControl';
import { useCallOver } from '@/lib/useCallOver';

const STATUS_LABELS: Record<CallQueueMemberStatus, string> = {
  waiting: 'Waiting',
  calling: 'Ringing…',
  answered: 'Answered',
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
      void queue.endEntireQueue();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [webrtc.callStatus, queue.currentCallId, queue.statuses, queue.currentMember, queue.isActive]);

  useCallOver(queue.currentCallId, () => {
    if (!queue.currentCallId || !queue.currentMember) return;
    if (ignoreEndedCallId.current === queue.currentCallId) return;
    const answered = queue.statuses[queue.currentMember.uid] === 'answered';
    ignoreEndedCallId.current = queue.currentCallId;
    webrtc.endCall();
    void (answered ? queue.endEntireQueue() : queue.skipCurrent());
  });

  useEffect(() => {
    if (!queue.currentCallId || !queue.currentMember) return;
    if (queue.ringSecondsLeft > 0 || webrtc.error) return;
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
      ? 'Getting ready…'
      : queue.isComplete
        ? ''
        : `Person ${Math.min(queue.currentIndex + 1, queue.members.length)} of ${queue.members.length}`;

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

  const handleEndQueue = async () => {
    if (busy) return;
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
          <h2 className="text-2xl font-bold">Finished calling</h2>
          <p className="mt-2 text-white/60">
            {answered.length === 0
              ? 'No one answered this time. You can send a message instead.'
              : answered.length === 1
                ? '1 person answered'
                : `${answered.length} people answered`}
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
                  Not reached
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
          <button
            type="button"
            onClick={handleCloseSummary}
            className="min-h-touch w-full rounded-full bg-white font-semibold text-navy hover:bg-white/90"
          >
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
          Calling your family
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

          <h2 className="text-2xl font-bold">{current?.displayName ?? 'Getting ready…'}</h2>

          <p className="mt-4 text-base font-medium text-accent">
            {webrtc.error ??
              (currentStatus === 'answered'
                ? 'Connected'
                : currentStatus
                  ? STATUS_LABELS[currentStatus]
                  : 'Getting ready…')}
          </p>

          {callType === 'video' && webrtc.localStream && (
            <video
              ref={localVideoRef}
              autoPlay
              playsInline
              muted
              className="mt-4 h-24 w-[4.5rem] rounded-xl object-cover"
            />
          )}

          {callType === 'video' && (
            <button
              type="button"
              onClick={() => void webrtc.switchCamera()}
              className="mt-4 flex min-h-touch items-center gap-2 rounded-full bg-white/15 px-5 py-3 font-semibold"
            >
              <SwitchCamera className="h-5 w-5" />
              Flip
            </button>
          )}
        </div>

        <div className="mx-auto mt-8 w-full max-w-md">
          <p className="mb-3 text-sm font-semibold text-white/60">Who we’re calling</p>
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

      <div className="flex items-start justify-center gap-12 border-t border-white/10 px-4 py-4">
        {currentStatus !== 'answered' && !webrtc.error && (
          <CallControl
            label="Next person"
            icon={SkipForward}
            onClick={() => void handleSkip()}
            disabled={busy || !current}
          />
        )}
        <CallControl
          label={currentStatus === 'answered' ? 'Hang up' : 'Stop calling'}
          icon={PhoneOff}
          onClick={() => void handleEndQueue()}
          tone="danger"
          disabled={busy}
        />
      </div>
    </div>
  );
}
