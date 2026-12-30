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
import { CheckCircle2, CircleDashed, Phone, PhoneOff, SkipForward, XCircle } from 'lucide-react';
import { Avatar } from '@/components/Avatar';
import { CallControl } from '@/components/CallControl';
import { CallOverlay } from '@/components/CallOverlay';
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
  if (status === 'waiting') {
    return <CircleDashed className="h-5 w-5 text-white/40" aria-label="Waiting" />;
  }
  return <XCircle className="h-5 w-5 text-navy/30" aria-label={STATUS_LABELS[status]} />;
}

/** One answered call. Each gets its own connection, so nothing is left over. */
function AnsweredCall({
  callId,
  member,
  callerUid,
  callType,
  onOver,
}: {
  callId: string;
  member: FamilyMember;
  callerUid: string;
  callType: CallType;
  onOver: () => void;
}) {
  const webrtc = useWebRTC({ callId, uid: callerUid, isInitiator: true, callType });

  useEffect(() => {
    void webrtc.startCall();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const hangUp = () => {
    webrtc.endCall();
    onOver();
  };

  const wasConnected = useRef(false);
  useEffect(() => {
    if (webrtc.callStatus === 'active') wasConnected.current = true;
    if (webrtc.callStatus === 'ended' && wasConnected.current) hangUp();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [webrtc.callStatus]);

  useCallOver(callId, hangUp);

  return (
    <CallOverlay
      call={webrtc}
      participantName={member.displayName}
      participantPhotoURL={member.photoURL}
      isCallee // They have already answered, so say it is connecting.
      onEndCall={hangUp}
    />
  );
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

  const stop = () => {
    closedRef.current = true;
    queue.endEntireQueue();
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

  if (queue.currentCallId && queue.currentMember) {
    return (
      <AnsweredCall
        key={queue.currentCallId}
        callId={queue.currentCallId}
        member={queue.currentMember}
        callerUid={callerUid}
        callType={callType}
        onOver={queue.callFinished}
      />
    );
  }

  const title = queue.nextMember
    ? `Next: ${queue.nextMember.displayName}`
    : queue.currentMember
      ? `Calling ${queue.currentMember.displayName}…`
      : 'Calling your family';

  return (
    <div className="fixed inset-0 z-[100] flex flex-col bg-navy-dark text-white">
      <header className="border-b border-white/10 px-4 py-4 text-center">
        <h2 className="text-lg font-semibold">{title}</h2>
        <p className="mt-1 text-sm text-white/60">
          {micError ?? 'Press someone to call them now.'}
        </p>
      </header>

      <div className="flex flex-1 flex-col overflow-y-auto px-4 py-6">
        <div className="mx-auto w-full max-w-md">
          <p className="mb-3 text-sm font-semibold text-white/60">Who we’re calling</p>
          <ul className="space-y-2">
            {queue.members.map((member) => {
              const status = queue.statuses[member.uid];
              return (
                <li key={member.uid}>
                  <button
                    type="button"
                    onClick={() => queue.callNow(member.uid)}
                    disabled={status === 'calling'}
                    className={`flex min-h-touch w-full items-center gap-3 rounded-xl px-3 py-2 ${
                      status === 'calling' ? 'bg-white/15' : 'bg-white/5 hover:bg-white/10'
                    }`}
                  >
                    <QueueStatusIcon status={status} />
                    <Avatar name={member.displayName} photoURL={member.photoURL} size="sm" />
                    <span className="min-w-0 flex-1 text-left">
                      <span className="block truncate font-medium">{member.displayName}</span>
                      <span className="block truncate text-xs text-white/40">
                        {STATUS_LABELS[status]}
                      </span>
                    </span>
                  </button>
                </li>
              );
            })}
          </ul>
        </div>
      </div>

      <div className="flex items-start justify-center gap-12 border-t border-white/10 px-4 py-4">
        {queue.hasNext && (
          <CallControl label="Next person" icon={SkipForward} onClick={queue.callNext} />
        )}
        <CallControl
          label="Stop calling"
          icon={PhoneOff}
          onClick={micError ? onClose : stop}
          tone="danger"
        />
      </div>
    </div>
  );
}
