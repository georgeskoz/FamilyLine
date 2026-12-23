'use client';

import { useEffect, useRef, useState } from 'react';
import { PhoneOff, Mic, MicOff, SwitchCamera, Video, VideoOff } from 'lucide-react';
import { CallStatus } from '@familyline/shared';
import { Avatar } from '@/components/Avatar';
import { CallControl } from '@/components/CallControl';
import { playRingback } from '@/lib/phoneTones';

interface CallOverlayProps {
  localStream: MediaStream | null;
  remoteStream: MediaStream | null;
  callStatus: CallStatus;
  error?: string | null;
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
  error,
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

  const failed = callStatus === 'ended' && Boolean(error);
  const statusLabel = failed
    ? error
    : callStatus === 'ringing'
      ? isCallee
        ? 'Connecting…'
        : 'Calling…'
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
        <p className="mt-2 max-w-sm text-center text-white/80" role="status">
          {statusLabel}
        </p>

        {callType === 'video' && localStream && (
          <video
            ref={localVideoRef}
            autoPlay
            playsInline
            muted
            className="absolute bottom-44 right-4 h-28 w-20 rounded-xl object-cover shadow-lg"
          />
        )}
      </div>

      {failed ? (
        <div className="px-6 pb-12">
          <button type="button" onClick={onEndCall} className="btn-secondary mx-auto flex">
            Close
          </button>
        </div>
      ) : (
        <div className="flex items-start justify-center gap-5 pb-12">
          <CallControl
            label={muted ? 'Unmute' : 'Mute'}
            icon={muted ? MicOff : Mic}
            onClick={toggleMute}
          />
          {callType === 'video' && onFlipCamera && (
            <CallControl label="Flip" icon={SwitchCamera} onClick={onFlipCamera} />
          )}
          {callType === 'video' && (
            <CallControl
              label={videoOff ? 'Camera on' : 'Camera off'}
              icon={videoOff ? Video : VideoOff}
              onClick={toggleVideo}
            />
          )}
          <CallControl label="Hang up" icon={PhoneOff} onClick={onEndCall} tone="danger" />
        </div>
      )}
    </div>
  );
}
