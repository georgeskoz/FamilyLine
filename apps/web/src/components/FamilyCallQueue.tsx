'use client';

import { useEffect, useRef, useState } from 'react';
import {
  CallQueueMemberStatus,
  FamilyMember,
  MAX_ON_VIDEO_CALL,
  UseCallQueueOptions,
  describeMediaError,
  useCallQueue,
} from '@familyline/shared';
import { CheckCircle2, Mic, MicOff, PhoneOff, SwitchCamera, Video, VideoOff } from 'lucide-react';
import { Avatar } from '@/components/Avatar';
import { CallControl } from '@/components/CallControl';
import {
  CallPersonRow,
  PERSON_LABELS,
  PersonSound,
  VideoGrid,
  videosOf,
} from '@/components/GroupCallView';
import { playRingback } from '@/lib/phoneTones';

const STATUS_LABELS: Record<CallQueueMemberStatus, string> = {
  waiting: 'Waiting',
  calling: 'Ringing…',
  answered: 'Connected',
  left: 'Left',
  failed: 'Can’t connect',
  skipped: 'Skipped',
  no_answer: 'No answer',
  coming: 'Coming',
  later: 'Later',
};

interface FamilyCallQueueProps extends UseCallQueueOptions {
  members: FamilyMember[];
  onClose: () => void;
}

/**
 * Asks for the microphone before anyone's phone rings: the person who answers
 * shouldn't have to wait for that question.
 */
export function FamilyCallQueue(props: FamilyCallQueueProps) {
  const [media, setMedia] = useState<MediaStream | null>(null);
  const [error, setError] = useState<string | null>(null);
  const { callType, onClose } = props;

  useEffect(() => {
    let closed = false;
    let opened: MediaStream | null = null;
    const stop = () => opened?.getTracks().forEach((track) => track.stop());
    navigator.mediaDevices
      .getUserMedia({ audio: true, video: callType === 'video' ? { facingMode: 'user' } : false })
      .then((stream) => {
        opened = stream;
        if (closed) stop();
        else setMedia(stream);
      })
      .catch((err) => setError(describeMediaError(err, callType)));
    return () => {
      closed = true;
      stop();
    };
  }, [callType]);

  if (media) return <FamilyCall {...props} media={media} />;
  return (
    <div className="fixed inset-0 z-[100] flex flex-col items-center justify-center gap-8 bg-navy-dark px-6 text-white">
      <p className="max-w-sm text-center text-lg" role="status">
        {error ?? 'Getting ready…'}
      </p>
      <CallControl label="Close" icon={PhoneOff} onClick={onClose} tone="danger" />
    </div>
  );
}

function useSeconds(running: boolean) {
  const [seconds, setSeconds] = useState(0);
  useEffect(() => {
    if (!running) return;
    const timer = setInterval(() => setSeconds((s) => s + 1), 1000);
    return () => clearInterval(timer);
  }, [running]);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
}

function FamilyCall({
  members,
  media,
  onClose,
  ...options
}: FamilyCallQueueProps & { media: MediaStream }) {
  const queue = useCallQueue(options, media);
  const startedRef = useRef(false);
  const [muted, setMuted] = useState(false);
  const [hint, setHint] = useState('');
  const isOnCall = queue.onCallCount > 0;
  const time = useSeconds(isOnCall);

  useEffect(() => {
    if (startedRef.current) return;
    startedRef.current = true;
    queue.startQueue(members);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Once someone has answered, ringing would get in the way of talking.
  const isRingingOut = queue.isActive && queue.answeredUids.length === 0;
  useEffect(() => (isRingingOut ? playRingback() : undefined), [isRingingOut]);

  const toggleMute = () => {
    media.getAudioTracks().forEach((track) => {
      track.enabled = muted;
    });
    setMuted(!muted);
  };

  const toggleVideo = async () => {
    if (!queue.cameraOn && queue.onCallCount + 1 > MAX_ON_VIDEO_CALL) {
      setHint(`Video works with up to ${MAX_ON_VIDEO_CALL} people on the call.`);
      return;
    }
    setHint('');
    try {
      await queue.setCameraOn(!queue.cameraOn);
    } catch (err) {
      console.error('[call] camera failed:', err);
      setHint(
        'We can’t use your camera. Allow it for this website, then try again. You can keep talking.'
      );
    }
  };

  if (queue.isComplete) {
    const missed = queue.members.filter((m) => !queue.answeredUids.includes(m.uid));
    const answered = queue.members.filter((m) => queue.answeredUids.includes(m.uid));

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
            onClick={onClose}
            className="min-h-touch w-full rounded-full bg-white font-semibold text-navy hover:bg-white/90"
          >
            Done
          </button>
        </div>
      </div>
    );
  }

  const videos = [
    ...(queue.cameraOn ? [{ name: 'You', stream: queue.localStream }] : []),
    ...videosOf(queue.people),
  ];

  return (
    <div className="fixed inset-0 z-[100] flex flex-col bg-navy-dark text-white">
      <header className="px-4 py-4 text-center">
        <h2 className="text-2xl font-bold">Family call</h2>
        <p className="mt-1 text-lg text-white/80" role="status">
          {isOnCall
            ? time
            : queue.ringingMember
              ? `Calling ${queue.ringingMember.displayName}…`
              : 'Connecting…'}
        </p>
      </header>

      {queue.people.map((person) => (
        <PersonSound key={person.uid} stream={person.stream} />
      ))}
      <VideoGrid videos={videos} />

      <div className="min-h-0 flex-[2] overflow-y-auto px-4">
        <ul className="mx-auto w-full max-w-md space-y-2">
          {queue.members.map((member) => {
            const status = queue.statuses[member.uid];
            const person = queue.people.find((p) => p.uid === member.uid);
            return (
              <CallPersonRow
                key={member.uid}
                name={member.displayName}
                phone={member.phone}
                photoURL={member.photoURL}
                status={
                  status === 'answered'
                    ? PERSON_LABELS[person?.state ?? 'connecting']
                    : STATUS_LABELS[status]
                }
                isConnected={status === 'answered' && person?.state === 'connected'}
                isOnCall={status === 'answered' || status === 'calling'}
                canCall={!queue.isFull}
                onCall={() => queue.callNow(member.uid)}
                onEnd={() => queue.endPerson(member.uid)}
              />
            );
          })}
        </ul>
        {(hint || queue.isFull) && (
          <p className="mx-auto mt-3 max-w-sm text-center text-white/80">
            {hint || `The call is full. Up to ${queue.limit} people can talk at once.`}
          </p>
        )}
      </div>

      {isOnCall && (queue.ringingMember || queue.hasNext) && (
        <button
          type="button"
          onClick={queue.stopCalling}
          className="min-h-touch self-center px-6 font-semibold underline"
        >
          Stop calling
        </button>
      )}
      {isOnCall ? (
        <div className="mx-4 mb-6 mt-2 flex items-start justify-center gap-2 self-center rounded-[2rem] bg-white/10 px-4 pb-4 pt-5 sm:gap-5 sm:px-8">
          <CallControl
            label="Video"
            icon={queue.cameraOn ? Video : VideoOff}
            pressed={queue.cameraOn}
            onClick={() => void toggleVideo()}
          />
          <CallControl
            label="Mute"
            icon={muted ? MicOff : Mic}
            pressed={muted}
            onClick={toggleMute}
          />
          {queue.cameraOn && (
            <CallControl
              label="Flip"
              icon={SwitchCamera}
              onClick={() =>
                void queue.switchCamera().catch((err) => console.error('[call] flip failed:', err))
              }
            />
          )}
          <CallControl label="End" icon={PhoneOff} onClick={queue.endCall} tone="danger" />
        </div>
      ) : (
        <div className="mb-8 mt-2 flex justify-center">
          <CallControl label="Stop calling" icon={PhoneOff} onClick={queue.endCall} tone="danger" />
        </div>
      )}
    </div>
  );
}
