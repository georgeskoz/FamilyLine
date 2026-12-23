'use client';

import { useEffect, useRef, useState } from 'react';
import { PhoneOff, Mic, MicOff, SwitchCamera, Video, VideoOff } from 'lucide-react';
import { CallStatus } from '@familyline/shared';
import { Avatar } from '@/components/Avatar';
import { playRingback } from '@/lib/phoneTones';

interface CallOverlayProps {
  localStream: MediaStream | null;
  remoteStream: MediaStream | null;
  callStatus: CallStatus;
  callType: 'voice' | 'video';
  participantName: string;
  participantPhotoURL?: string;
  familyCallBanner?: string;
  isCallee?: boolean;
  onEndCall: () => void;
  onFlipCamera?: () => void;
}

export function CallOverlay({
  localStream,
  remoteStream,
  callStatus,
  callType,
  participantName,
  participantPhotoURL,
  familyCallBanner,
  isCallee = false,
  onEndCall,
  onFlipCamera,
}: CallOverlayProps) {
  const localVideoRef = useRef<HTMLVideoElement>(null);
  const remoteVideoRef = useRef<HTMLVideoElement>(null);
  const remoteAudioRef = useRef<HTMLAudioElement>(null);
  const [muted, setMuted] = useState(false);
  const [videoOff, setVideoOff] = useState(false);

  useEffect(() => {
    if (localVideoRef.current && localStream) {
      localVideoRef.current.srcObject = localStream;
    }
  }, [localStream]);

  useEffect(() => {
    if (remoteVideoRef.current && remoteStream) {
      remoteVideoRef.current.srcObject = remoteStream;
    }
    if (remoteAudioRef.current && remoteStream) {
      remoteAudioRef.current.srcObject = remoteStream;
    }
  }, [remoteStream]);

  const isRingingOut = callStatus === 'ringing' && !isCallee && localStream !== null;
  useEffect(() => (isRingingOut ? playRingback() : undefined), [isRingingOut]);

  const toggleMute = () => {
    if (localStream) {
      localStream.getAudioTracks().forEach((t) => {
        t.enabled = muted;
      });
      setMuted(!muted);
    }
  };

  const toggleVideo = () => {
    if (localStream) {
      localStream.getVideoTracks().forEach((t) => {
        t.enabled = videoOff;
      });
      setVideoOff(!videoOff);
    }
  };

  const statusLabel =
    callStatus === 'ringing'
      ? isCallee
        ? 'Connecting...'
        : 'Calling...'
      : callStatus === 'active'
        ? 'Connected'
        : 'Call ended';

  return (
    <div className="fixed inset-0 z-[100] flex flex-col bg-navy-dark">
      {familyCallBanner && (
        <div className="bg-accent/90 px-4 py-2 text-center text-sm font-medium text-white">
          {familyCallBanner}
        </div>
      )}
      <div className="flex flex-1 flex-col items-center justify-center p-4">
        {callType === 'video' && remoteStream ? (
          <video
            ref={remoteVideoRef}
            autoPlay
            playsInline
            className="h-full w-full max-h-[60vh] rounded-2xl object-cover"
          />
        ) : (
          <Avatar
            name={participantName}
            photoURL={participantPhotoURL}
            size="xl"
            className="bg-accent/20 text-white"
          />
        )}

        {/* A video call plays sound through its video; a voice call needs this. */}
        {callType === 'voice' && <audio ref={remoteAudioRef} autoPlay />}

        <p className="mt-4 text-xl font-semibold text-white">{participantName}</p>
        <p className="mt-1 text-sm text-white/60">{statusLabel}</p>

        {callType === 'video' && localStream && (
          <video
            ref={localVideoRef}
            autoPlay
            playsInline
            muted
            className="absolute bottom-32 right-4 h-28 w-20 rounded-xl object-cover shadow-lg"
          />
        )}
      </div>

      <div className="flex items-center justify-center gap-6 pb-12">
        <button
          type="button"
          onClick={toggleMute}
          className="flex min-h-touch min-w-touch items-center justify-center rounded-full bg-white/20 text-white"
          aria-label={muted ? 'Unmute' : 'Mute'}
        >
          {muted ? <MicOff className="h-6 w-6" /> : <Mic className="h-6 w-6" />}
        </button>

        {callType === 'video' && onFlipCamera && (
          <button
            type="button"
            onClick={onFlipCamera}
            className="flex min-h-touch min-w-touch items-center justify-center rounded-full bg-white/20 text-white"
            aria-label="Flip camera"
          >
            <SwitchCamera className="h-6 w-6" />
          </button>
        )}

        {callType === 'video' && (
          <button
            type="button"
            onClick={toggleVideo}
            className="flex min-h-touch min-w-touch items-center justify-center rounded-full bg-white/20 text-white"
            aria-label={videoOff ? 'Turn on camera' : 'Turn off camera'}
          >
            {videoOff ? <VideoOff className="h-6 w-6" /> : <Video className="h-6 w-6" />}
          </button>
        )}

        <button
          type="button"
          onClick={onEndCall}
          className="flex min-h-[56px] min-w-[56px] items-center justify-center rounded-full bg-red-500 text-white hover:bg-red-600"
          aria-label="End call"
        >
          <PhoneOff className="h-7 w-7" />
        </button>
      </div>
    </div>
  );
}
