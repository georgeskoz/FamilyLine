'use client';

import { useEffect, useRef, useState } from 'react';
import {
  CallType,
  CallQueueMemberStatus,
  FamilyMember,
  describeMediaError,
  useCallQueue,
  useWebRTC,
} from '@familyline/shared';
import { CheckCircle2, Phone, PhoneOff, XCircle } from 'lucide-react';
import { Avatar } from '@/components/Avatar';
import { CallControl } from '@/components/CallControl';
import { CallOverlay } from '@/components/CallOverlay';
import { useCallOver } from '@/lib/useCallOver';

const STATUS_LABELS: Record<CallQueueMemberStatus, string> = {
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
  return <XCircle className="h-5 w-5 text-navy/30" aria-label={STATUS_LABELS[status]} />;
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
  const closedRef = useRef(false);
  const [micError, setMicError] = useState<string | null>(null);

  useEffect(() => {
    if (startedRef.current) return;
    startedRef.current = true;
    // Ask for the microphone before anyone's phone rings: the person who
    // answers shouldn't have to wait for that question.
    navigator.mediaDevices
      .getUserMedia({ audio: true, video: callType === 'video' })
      .then((stream) => {
        stream.getTracks().forEach((track) => track.stop());
        if (!closedRef.current) queue.startQueue(members);
      })
      .catch((error) => setMicError(describeMediaError(error, callType)));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Someone answered, so connect to them.
  useEffect(() => {
    if (!queue.currentCallId) return;
    void webrtc.startCall();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [queue.currentCallId]);

  const hangUp = () => {
    closedRef.current = true;
    webrtc.endCall();
    queue.endEntireQueue();
  };

  const wasConnected = useRef(false);
  useEffect(() => {
    if (webrtc.callStatus === 'active') wasConnected.current = true;
    if (webrtc.callStatus === 'ended' && wasConnected.current && queue.isActive) hangUp();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [webrtc.callStatus, queue.isActive]);

  useCallOver(queue.currentCallId, hangUp);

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

  if (queue.currentMember) {
    return (
      <CallOverlay
        call={webrtc}
        participantName={queue.currentMember.displayName}
        participantPhotoURL={queue.currentMember.photoURL}
        isCallee // They have already answered, so say it is connecting.
        onEndCall={hangUp}
      />
    );
  }

  return (
    <div className="fixed inset-0 z-[100] flex flex-col bg-navy-dark text-white">
      <header className="border-b border-white/10 px-4 py-4 text-center">
        <h2 className="text-lg font-semibold">Calling your family</h2>
        <p className="mt-1 text-sm text-white/60">
          {micError ?? 'Everyone’s phone rings at once. The first to answer gets the call.'}
        </p>
      </header>

      <div className="flex flex-1 flex-col overflow-y-auto px-4 py-6">
        <div className="mx-auto w-full max-w-md">
          <p className="mb-3 text-sm font-semibold text-white/60">Who we’re calling</p>
          <ul className="space-y-2">
            {queue.members.map((member) => {
              const status = queue.statuses[member.uid];
              return (
                <li
                  key={member.uid}
                  className="flex items-center gap-3 rounded-xl bg-white/5 px-3 py-2"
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
        <CallControl
          label="Stop calling"
          icon={PhoneOff}
          onClick={micError ? onClose : hangUp}
          tone="danger"
        />
      </div>
    </div>
  );
}
