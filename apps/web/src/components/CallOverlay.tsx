'use client';

import { useEffect, useRef, useState } from 'react';
import { PhoneOff, Mic, MicOff, SwitchCamera, Video, VideoOff } from 'lucide-react';
import { UseWebRTCReturn } from '@familyline/shared';
import { Avatar } from '@/components/Avatar';
import { CallControl } from '@/components/CallControl';
import { playRingback } from '@/lib/phoneTones';

interface CallOverlayProps {
  call: UseWebRTCReturn;
  participantName: string;
  participantPhotoURL?: string;
  familyCallBanner?: string;
  isCallee?: boolean;
  onEndCall: () => void;
}

export function CallOverlay({
  call,
  participantName,
  participantPhotoURL,
  familyCallBanner,
  isCallee = false,
  onEndCall,
}: CallOverlayProps) {
  const { localStream, remoteStream, callStatus, error, cameraOn, peerCameraOn } = call;
  const localVideoRef = useRef<HTMLVideoElement>(null);
  const remoteVideoRef = useRef<HTMLVideoElement>(null);
  const remoteAudioRef = useRef<HTMLAudioElement>(null);
  const [muted, setMuted] = useState(false);
  const [cameraError, setCameraError] = useState('');

  const active = callStatus === 'active';
  const showRemoteVideo = active && peerCameraOn && remoteStream !== null;

  useEffect(() => {
    if (localVideoRef.current) localVideoRef.current.srcObject = localStream;
  }, [localStream, cameraOn]);

  useEffect(() => {
    if (remoteVideoRef.current) remoteVideoRef.current.srcObject = remoteStream;
  }, [remoteStream, showRemoteVideo]);

  useEffect(() => {
    if (remoteAudioRef.current) remoteAudioRef.current.srcObject = remoteStream;
  }, [remoteStream]);

  const isRingingOut = callStatus === 'ringing' && !isCallee && localStream !== null;
  useEffect(() => (isRingingOut ? playRingback() : undefined), [isRingingOut]);

  const toggleMute = () => {
    if (!localStream) return;
    localStream.getAudioTracks().forEach((t) => {
      t.enabled = muted;
    });
    setMuted(!muted);
  };

  const toggleVideo = async () => {
    setCameraError('');
    try {
      await call.setCameraOn(!cameraOn);
    } catch (err) {
      console.error('[call] camera failed:', err);
      setCameraError(
        'We can’t use your camera. Allow it for this website, then try again. You can keep talking.'
      );
    }
  };

  const flipCamera = async () => {
    try {
      await call.switchCamera();
    } catch (err) {
      console.error('[call] flip failed:', err);
    }
  };

  const failed = callStatus === 'ended' && Boolean(error);
  const statusLabel = failed
    ? error
    : callStatus === 'ringing'
      ? isCallee
        ? 'Connecting…'
        : 'Calling…'
      : active
        ? 'Connected'
        : 'Call ended';

  let hint = cameraError;
  if (!hint && active) {
    if (!call.canSwitchVideo) {
      hint = `${participantName} needs the newest version of FamilyLine to use video in this call.`;
    } else if (peerCameraOn && !cameraOn) {
      hint = `${participantName}’s camera is on. Press Video to turn on yours.`;
    } else if (cameraOn && !peerCameraOn) {
      hint = `${participantName}’s camera is off.`;
    }
  }

  return (
    <div className="fixed inset-0 z-[100] flex flex-col bg-navy-dark">
      {familyCallBanner && (
        <div className="bg-accent/90 px-4 py-2 text-center text-sm font-medium text-white">
          {familyCallBanner}
        </div>
      )}
      <div className="px-4 pt-8 text-center">
        <p className="text-2xl font-bold text-white">{participantName}</p>
        <p className="mx-auto mt-1 max-w-sm text-lg text-white/80" role="status">
          {statusLabel}
        </p>
      </div>

      {/* Sound plays here whether or not there is a picture, so switching to
          video and back never interrupts it. */}
      <audio ref={remoteAudioRef} autoPlay />

      <div className="relative flex min-h-0 flex-1 flex-col items-center justify-center gap-4 p-4">
        {showRemoteVideo ? (
          <video
            ref={remoteVideoRef}
            autoPlay
            playsInline
            muted
            className="min-h-0 w-full flex-1 rounded-2xl object-cover"
          />
        ) : (
          <Avatar
            name={participantName}
            photoURL={participantPhotoURL}
            size="xl"
            className="bg-accent/20 text-white"
          />
        )}

        {hint && <p className="max-w-sm text-center text-white/80">{hint}</p>}

        {cameraOn && (
          <video
            ref={localVideoRef}
            autoPlay
            playsInline
            muted
            className="absolute right-6 top-6 h-36 w-24 rounded-xl border border-white/50 object-cover shadow-lg"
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
        <div className="mx-4 mb-6 flex items-start justify-center gap-2 self-center rounded-[2rem] bg-white/10 px-4 pb-4 pt-5 sm:gap-5 sm:px-8">
          <CallControl
            label="Video"
            icon={cameraOn ? Video : VideoOff}
            pressed={cameraOn}
            onClick={() => void toggleVideo()}
            disabled={!call.canSwitchVideo}
          />
          <CallControl
            label="Mute"
            icon={muted ? MicOff : Mic}
            pressed={muted}
            onClick={toggleMute}
          />
          {cameraOn && (
            <CallControl label="Flip" icon={SwitchCamera} onClick={() => void flipCamera()} />
          )}
          <CallControl label="End" icon={PhoneOff} onClick={onEndCall} tone="danger" />
        </div>
      )}
    </div>
  );
}
