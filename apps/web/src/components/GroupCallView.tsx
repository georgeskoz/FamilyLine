'use client';

import { useEffect, useRef } from 'react';
import { CallPerson, CallPersonState } from '@familyline/shared';
import { Phone, PhoneOff } from 'lucide-react';
import { Avatar } from '@/components/Avatar';

export const PERSON_LABELS: Record<CallPersonState, string> = {
  connecting: 'Connecting…',
  connected: 'Connected',
  failed: 'Can’t connect',
  older_app: 'Hears only you',
};

/** Someone's sound. It plays whether or not their camera is on. */
export function PersonSound({ stream }: { stream: MediaStream | null }) {
  const audio = useRef<HTMLAudioElement>(null);
  useEffect(() => {
    if (audio.current) audio.current.srcObject = stream;
  }, [stream]);
  return <audio ref={audio} autoPlay />;
}

export function NamedVideo({ name, stream }: { name: string; stream: MediaStream | null }) {
  const video = useRef<HTMLVideoElement>(null);
  useEffect(() => {
    if (video.current) video.current.srcObject = stream;
  }, [stream]);
  return (
    <div className="relative min-h-0 overflow-hidden rounded-2xl bg-black/30">
      <video ref={video} autoPlay playsInline muted className="h-full w-full object-cover" />
      <span className="absolute bottom-2 left-2 max-w-[90%] truncate rounded-lg bg-black/60 px-2 py-0.5 text-sm text-white">
        {name}
      </span>
    </div>
  );
}

/** The cameras that are on, side by side. */
export function VideoGrid({ videos }: { videos: { name: string; stream: MediaStream | null }[] }) {
  if (videos.length === 0) return null;
  return (
    <div
      className={`grid min-h-0 flex-[3] auto-rows-fr gap-2 px-4 pb-3 ${
        videos.length > 2 ? 'grid-cols-2' : 'grid-cols-1 sm:auto-cols-fr sm:grid-flow-col'
      }`}
    >
      {videos.map((video) => (
        <NamedVideo key={video.name} {...video} />
      ))}
    </div>
  );
}

export const videosOf = (people: CallPerson[]) =>
  people.filter((p) => p.cameraOn && p.stream).map(({ name, stream }) => ({ name, stream }));

interface CallPersonRowProps {
  name: string;
  status: string;
  phone?: string;
  photoURL?: string;
  isConnected?: boolean;
  /** Their phone rings, or they are on the call. */
  isOnCall?: boolean;
  canCall?: boolean;
  onCall?: () => void;
  onEnd?: () => void;
}

/**
 * One person on a family call, on one line: their name and number, whether they
 * are connected, and a button to end their call or call them.
 */
export function CallPersonRow({
  name,
  status,
  phone,
  photoURL,
  isConnected,
  isOnCall,
  canCall = true,
  onCall,
  onEnd,
}: CallPersonRowProps) {
  const Icon = isOnCall ? PhoneOff : Phone;
  return (
    <li
      className={`flex items-center gap-3 rounded-2xl px-3 py-2 ${
        isOnCall ? 'bg-white/20' : 'bg-white/10'
      }`}
    >
      <Avatar name={name} photoURL={photoURL} size="sm" />
      <div className="min-w-0 flex-1">
        <p className="truncate font-semibold">{name}</p>
        {phone && <p className="truncate text-sm text-white/70">{phone}</p>}
      </div>
      <span
        className={`max-w-[7rem] text-right text-sm font-semibold ${
          isConnected ? 'text-emerald-300' : 'text-white/70'
        }`}
      >
        {status}
      </span>
      {onCall && onEnd && (
        <button
          type="button"
          onClick={isOnCall ? onEnd : onCall}
          disabled={!isOnCall && !canCall}
          aria-label={isOnCall ? `End the call with ${name}` : `Call ${name}`}
          className={`flex h-12 w-12 shrink-0 items-center justify-center rounded-full text-white disabled:opacity-40 ${
            isOnCall ? 'bg-red-500 hover:bg-red-600' : 'bg-emerald-600 hover:bg-emerald-700'
          }`}
        >
          <Icon className="h-5 w-5" aria-hidden />
        </button>
      )}
    </li>
  );
}
