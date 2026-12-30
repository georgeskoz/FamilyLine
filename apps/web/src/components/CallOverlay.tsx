'use client';

import { useEffect, useRef, useState } from 'react';
import { PhoneOff, Mic, MicOff, SwitchCamera, Video, VideoOff } from 'lucide-react';
import { FamilyMember, MAX_ON_VIDEO_CALL, UseWebRTCReturn } from '@familyline/shared';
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

interface CallOverlayProps {
  call: UseWebRTCReturn;
  participantName: string;
  participantPhotoURL?: string;
  familyCallBanner?: string;
  /** Their numbers and photos, for a family call. */
  family?: FamilyMember[];
  callerUid?: string;
  isCallee?: boolean;
  onEndCall: () => void;
}

export function CallOverlay({
  call,
  participantName,
  participantPhotoURL,
  familyCallBanner,
  family = [],
  callerUid,
  isCallee = false,
  onEndCall,
}: CallOverlayProps) {
  const { localStream, remoteStream, callStatus, error, cameraOn, peerCameraOn, people } = call;
  const localVideoRef = useRef<HTMLVideoElement>(null);
  const remoteVideoRef = useRef<HTMLVideoElement>(null);
  const remoteAudioRef = useRef<HTMLAudioElement>(null);
  const [muted, setMuted] = useState(false);
  const [cameraError, setCameraError] = useState('');

  const active = callStatus === 'active';
  const isGroup = active && people.length > 0;
  const showRemoteVideo = active && !isGroup && peerCameraOn && remoteStream !== null;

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
    // The caller and this person come on top of the others.
    if (!cameraOn && people.length + 2 > MAX_ON_VIDEO_CALL) {
      setCameraError(`Video works with up to ${MAX_ON_VIDEO_CALL} people on the call.`);
      return;
    }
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

  const contactOf = (uid?: string) => {
    const member = family.find((m) => m.uid === uid);
    return { phone: member?.phone, photoURL: member?.photoURL };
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
  if (!hint && active && !isGroup) {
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
        <p className="text-2xl font-bold text-white">{isGroup ? 'Family call' : participantName}</p>
        <p className="mx-auto mt-1 max-w-sm text-lg text-white/80" role="status">
          {statusLabel}
        </p>
      </div>

      {/* Sound plays here whether or not there is a picture, so switching to
          video and back never interrupts it. */}
      <audio ref={remoteAudioRef} autoPlay />
      {people.map((person) => (
        <PersonSound key={person.uid} stream={person.stream} />
      ))}

      <div className="relative flex min-h-0 flex-1 flex-col items-center justify-center gap-4 p-4">
        {showRemoteVideo ? (
          <video
            ref={remoteVideoRef}
            autoPlay
            playsInline
            muted
            className="min-h-0 w-full flex-1 rounded-2xl object-cover"
          />
        ) : isGroup ? (
          <div className="flex min-h-0 w-full flex-1 flex-col">
            <VideoGrid
              videos={[
                ...(cameraOn ? [{ name: 'You', stream: localStream }] : []),
                ...(peerCameraOn ? [{ name: participantName, stream: remoteStream }] : []),
                ...videosOf(people),
              ]}
            />
            <ul className="mx-auto min-h-0 w-full max-w-md flex-[2] space-y-2 overflow-y-auto text-white">
              <CallPersonRow
                name={participantName}
                {...contactOf(callerUid)}
                status={PERSON_LABELS.connected}
                isConnected
                isOnCall
              />
              {people.map((person) => (
                <CallPersonRow
                  key={person.uid}
                  name={person.name}
                  {...contactOf(person.uid)}
                  status={PERSON_LABELS[person.state]}
                  isConnected={person.state === 'connected'}
                  isOnCall
                />
              ))}
            </ul>
          </div>
        ) : (
          <Avatar
            name={participantName}
            photoURL={participantPhotoURL}
            size="xl"
            className="bg-accent/20 text-white"
          />
        )}

        {hint && <p className="max-w-sm text-center text-white/80">{hint}</p>}

        {cameraOn && !isGroup && (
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
