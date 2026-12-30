'use client';

import { useState, useEffect, useRef, useCallback } from 'react';
import Peer from 'simple-peer';
import { ref, set, onValue, push, remove, update } from 'firebase/database';
import { getRtdb } from './firebaseConfig';
import { getIceServers } from './iceServers';
import { CallStatus, CallType } from './types';
import { CallPerson, GroupCall } from './groupCall';
import { decodeCallSignal, flattenIceCandidate, toSimplePeerIceSignal } from './callSignaling';

export interface UseWebRTCOptions {
  callId: string;
  uid: string;
  isInitiator: boolean;
  callType: CallType;
}

export interface UseWebRTCReturn {
  startCall: () => Promise<void>;
  answerCall: () => Promise<void>;
  endCall: () => void;
  switchCamera: () => Promise<void>;
  /** Turn this person's camera on or off mid-call. Rejects if it can't start. */
  setCameraOn: (on: boolean) => Promise<void>;
  cameraOn: boolean;
  peerCameraOn: boolean;
  /** False until connected, or if the other app is too old to show it. */
  canSwitchVideo: boolean;
  localStream: MediaStream | null;
  remoteStream: MediaStream | null;
  /** Others on a family call that this person answered, without the caller. */
  people: CallPerson[];
  callStatus: CallStatus;
  error: string | null;
}

const CALL_FAILED_MESSAGE = 'We couldn’t connect this call. Please try again.';

/** Why a call could not start, for the person making it. */
export function describeMediaError(err: unknown, callType: CallType): string {
  console.error('[webrtc] call setup failed:', err);
  const name = err instanceof Error ? err.name : '';
  const devices = callType === 'video' ? 'microphone and camera' : 'microphone';
  if (name === 'NotAllowedError') {
    return `Your browser is blocking your ${devices}. Allow it for this website, then call again.`;
  }
  if (name === 'NotFoundError' || name === 'NotReadableError') {
    return `We can’t use your ${devices}. Check that it’s connected and not in use, then call again.`;
  }
  return CALL_FAILED_MESSAGE;
}

/** simple-peer has no public way to reach the connection it wraps. */
function connectionOf(peer: Peer.Instance | null): RTCPeerConnection | undefined {
  return (peer as unknown as { _pc?: RTCPeerConnection } | null)?._pc;
}

function videoTransceiverOf(peer: Peer.Instance | null): RTCRtpTransceiver | undefined {
  return connectionOf(peer)
    ?.getTransceivers()
    .find((item) => item.receiver.track.kind === 'video');
}

type SimplePeerSignal = Parameters<Peer.Instance['signal']>[0];

function applySignal(peer: Peer.Instance, raw: unknown): boolean {
  const data = decodeCallSignal(raw);
  if (!data || peer.destroyed) return false;
  try {
    if (data.type === 'offer' || data.type === 'answer') {
      peer.signal(data as SimplePeerSignal);
      return true;
    }
    const ice = flattenIceCandidate(data);
    if (ice) {
      peer.signal(toSimplePeerIceSignal(ice) as SimplePeerSignal);
      return true;
    }
  } catch {
    // Invalid or out-of-order signal — wait for the next update.
  }
  return false;
}

export function useWebRTC({
  callId,
  uid,
  isInitiator,
  callType,
}: UseWebRTCOptions): UseWebRTCReturn {
  const [localStream, setLocalStream] = useState<MediaStream | null>(null);
  const [remoteStream, setRemoteStream] = useState<MediaStream | null>(null);
  const [callStatus, setCallStatus] = useState<CallStatus>('ringing');
  const [error, setError] = useState<string | null>(null);

  // Every call carries room for video, so either person can turn their camera
  // on or off without reconnecting. Each side announces its own camera at
  // calls/{callId}/camera/{uid}; app versions that don't can't show it mid-call.
  const [cameraOn, setCameraOnState] = useState(false);
  const [announcedPeerCamera, setAnnouncedPeerCamera] = useState<boolean | null>(null);
  const cameraOnRef = useRef(false);
  const cameraChangingRef = useRef(false);

  const peerRef = useRef<Peer.Instance | null>(null);
  const groupRef = useRef<GroupCall | null>(null);
  const [people, setPeople] = useState<CallPerson[]>([]);
  const localStreamRef = useRef<MediaStream | null>(null);
  const facingRef = useRef<'user' | 'environment'>('user');
  const pendingSignalsRef = useRef<unknown[]>([]);
  const remoteReadyRef = useRef(false);
  const answerAppliedRef = useRef(false);
  const appliedIceRef = useRef(new Set<string>());

  const callPath = `calls/${callId}`;
  const offerRef = ref(getRtdb(), `${callPath}/offer`);
  const answerRef = ref(getRtdb(), `${callPath}/answer`);

  const getMediaStream = useCallback(async (): Promise<MediaStream> => {
    const constraints: MediaStreamConstraints = {
      audio: true,
      video: callType === 'video' ? { facingMode: 'user' } : false,
    };
    return navigator.mediaDevices.getUserMedia(constraints);
  }, [callType]);

  const announceCamera = useCallback(
    (on: boolean) => {
      set(ref(getRtdb(), `${callPath}/camera/${uid}`), on).catch((err) =>
        console.error('[webrtc] could not announce camera', err)
      );
    },
    [callPath, uid]
  );

  const updateCameraOn = useCallback((on: boolean) => {
    cameraOnRef.current = on;
    setCameraOnState(on);
  }, []);

  const leaveGroup = useCallback(() => {
    groupRef.current?.close();
    groupRef.current = null;
    setPeople([]);
  }, []);

  const flushPendingSignals = useCallback((peer: Peer.Instance) => {
    const pending = pendingSignalsRef.current;
    pendingSignalsRef.current = [];
    for (const raw of pending) {
      applySignal(peer, raw);
    }
  }, []);

  const queueOrApplySignal = useCallback(
    (raw: unknown, { isSdp }: { isSdp: boolean }) => {
      const peer = peerRef.current;
      if (!peer || peer.destroyed) {
        pendingSignalsRef.current.push(raw);
        return;
      }
      if (!isSdp && !remoteReadyRef.current) {
        pendingSignalsRef.current.push(raw);
        return;
      }
      const applied = applySignal(peer, raw);
      if (applied && isSdp) {
        remoteReadyRef.current = true;
        flushPendingSignals(peer);
      }
    },
    [flushPendingSignals]
  );

  const createPeer = useCallback(
    (initiator: boolean, stream: MediaStream, iceServers: RTCIceServer[]): Peer.Instance => {
      const peer = new Peer({
        initiator,
        trickle: true,
        stream,
        config: { iceServers, iceCandidatePoolSize: 10 },
      });

      if (initiator) {
        if (stream.getVideoTracks().length === 0) {
          peer.addTransceiver('video', { direction: 'sendrecv', streams: [stream] });
        }
      } else {
        // Runs once the offer is in, before the answer is written.
        connectionOf(peer)?.addEventListener('signalingstatechange', () => {
          if (connectionOf(peer)?.signalingState !== 'have-remote-offer') return;
          const video = videoTransceiverOf(peer);
          if (!video || video.sender.track) return;
          video.direction = 'sendrecv';
          video.sender.setStreams?.(stream);
        });
      }

      peer.on('signal', async (data) => {
        try {
          if (data.type === 'offer') {
            await set(offerRef, JSON.stringify({ type: 'offer', sdp: data.sdp }));
            announceCamera(cameraOnRef.current);
            return;
          }
          if (data.type === 'answer') {
            await set(answerRef, JSON.stringify({ type: 'answer', sdp: data.sdp }));
            announceCamera(cameraOnRef.current);
            return;
          }
          const ice = flattenIceCandidate(data);
          if (!ice) return;
          const candidateRef = push(ref(getRtdb(), `${callPath}/candidates/${uid}`));
          await set(candidateRef, JSON.stringify(ice));
        } catch (err) {
          console.error('[webrtc] signal write failed', err);
        }
      });

      let connected = false;

      peer.on('stream', (remote) => {
        setRemoteStream(remote);
        setCallStatus('active');
      });

      peer.on('connect', () => {
        connected = true;
        setCallStatus('active');
      });

      peer.on('close', () => {
        setCallStatus('ended');
      });

      peer.on('error', (err) => {
        console.error('[webrtc] connection failed:', err);
        // The other person hanging up also arrives here as an error.
        if (!connected) setError(CALL_FAILED_MESSAGE);
        setCallStatus('ended');
      });

      return peer;
    },
    [announceCamera, callPath, offerRef, answerRef, uid]
  );

  const cleanup = useCallback(
    async (removeSignaling: boolean) => {
      leaveGroup();
      if (peerRef.current) {
        peerRef.current.destroy();
        peerRef.current = null;
      }
      if (localStreamRef.current) {
        localStreamRef.current.getTracks().forEach((track) => track.stop());
        localStreamRef.current = null;
      }
      pendingSignalsRef.current = [];
      remoteReadyRef.current = false;
      answerAppliedRef.current = false;
      appliedIceRef.current = new Set();
      setLocalStream(null);
      setRemoteStream(null);
      updateCameraOn(false);
      if (removeSignaling && callId) {
        try {
          await remove(ref(getRtdb(), `calls/${callId}`));
        } catch {
          // RTDB path may already be removed
        }
      }
    },
    [callId, leaveGroup, updateCameraOn]
  );

  const startCall = useCallback(async () => {
    if (!callId) return;
    try {
      setError(null);
      setCallStatus('ringing');
      // Asked for while the microphone starts, so it rarely adds a wait.
      const relay = getIceServers(callId);
      const stream = await getMediaStream();
      localStreamRef.current = stream;
      setLocalStream(stream);
      updateCameraOn(stream.getVideoTracks().length > 0);

      const iceServers = await relay;
      // The call ended while it was starting.
      if (localStreamRef.current !== stream) return;
      const peer = createPeer(true, stream, iceServers);
      peerRef.current = peer;
      const pending = pendingSignalsRef.current;
      pendingSignalsRef.current = [];
      for (const raw of pending) {
        const data = decodeCallSignal(raw);
        const isSdp = data?.type === 'offer' || data?.type === 'answer';
        queueOrApplySignal(raw, { isSdp });
      }

      await set(ref(getRtdb(), `${callPath}/status`), {
        callerUid: uid,
        status: 'ringing',
        createdAt: Date.now(),
      });
    } catch (err) {
      setError(describeMediaError(err, callType));
      setCallStatus('ended');
    }
  }, [
    callId,
    callPath,
    callType,
    createPeer,
    getMediaStream,
    queueOrApplySignal,
    uid,
    updateCameraOn,
  ]);

  const answerCall = useCallback(async () => {
    if (!callId) return;
    try {
      setError(null);
      setCallStatus('ringing');
      // Asked for while the microphone starts, so it rarely adds a wait.
      const relay = getIceServers(callId);
      const stream = await getMediaStream();
      localStreamRef.current = stream;
      setLocalStream(stream);
      updateCameraOn(stream.getVideoTracks().length > 0);

      const iceServers = await relay;
      // The call ended while it was starting.
      if (localStreamRef.current !== stream) return;
      const peer = createPeer(false, stream, iceServers);
      peerRef.current = peer;

      const offerUnsub = onValue(offerRef, (snapshot) => {
        const offer = snapshot.val();
        if (!offer || remoteReadyRef.current) return;
        queueOrApplySignal(offer, { isSdp: true });
      });

      const candidatesUnsub = onValue(ref(getRtdb(), `${callPath}/candidates`), (snapshot) => {
        const allCandidates = snapshot.val();
        if (!allCandidates || typeof allCandidates !== 'object') return;
        Object.entries(allCandidates as Record<string, unknown>).forEach(
          ([candidateUid, candidates]) => {
            if (candidateUid === uid) return;
            if (typeof candidates !== 'object' || candidates === null) return;
            Object.entries(candidates as Record<string, unknown>).forEach(([key, candidate]) => {
              const id = `${candidateUid}/${key}`;
              if (appliedIceRef.current.has(id)) return;
              appliedIceRef.current.add(id);
              queueOrApplySignal(candidate, { isSdp: false });
            });
          }
        );
      });

      peer.on('close', () => {
        offerUnsub();
        candidatesUnsub();
      });

      // If the caller goes on to call others, connect to them too.
      const group = new GroupCall(uid, stream, stream.getVideoTracks()[0] ?? null, setPeople);
      groupRef.current = group;
      void group.join(callId);
    } catch (err) {
      setError(describeMediaError(err, callType));
      setCallStatus('ended');
    }
  }, [
    callId,
    callPath,
    callType,
    createPeer,
    getMediaStream,
    offerRef,
    queueOrApplySignal,
    uid,
    updateCameraOn,
  ]);

  const endCall = useCallback(() => {
    setCallStatus('ended');
    void cleanup(true);
  }, [cleanup]);

  const switchCamera = useCallback(async () => {
    const stream = localStreamRef.current;
    if (!stream) return;
    const next = facingRef.current === 'user' ? 'environment' : 'user';
    const fresh = await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: { facingMode: next },
    });
    const newTrack = fresh.getVideoTracks()[0];
    if (!newTrack) return;
    const old = stream.getVideoTracks()[0];
    const sender = videoTransceiverOf(peerRef.current)?.sender;
    if (old) {
      stream.removeTrack(old);
      old.stop();
    }
    stream.addTrack(newTrack);
    if (sender) await sender.replaceTrack(newTrack);
    await groupRef.current?.setCamera(newTrack);
    facingRef.current = next;
    setLocalStream(new MediaStream(stream.getTracks()));
  }, []);

  const setCameraOn = useCallback(
    async (on: boolean) => {
      const stream = localStreamRef.current;
      const sender = videoTransceiverOf(peerRef.current)?.sender;
      if (!stream || !sender || cameraChangingRef.current || cameraOnRef.current === on) return;
      cameraChangingRef.current = true;
      try {
        const existing = stream.getVideoTracks()[0];
        if (on && existing) {
          existing.enabled = true;
        } else if (on) {
          const fresh = await navigator.mediaDevices.getUserMedia({
            audio: false,
            video: { facingMode: 'user' },
          });
          const track = fresh.getVideoTracks()[0];
          if (localStreamRef.current !== stream) {
            // The call ended while the camera was starting.
            track.stop();
            return;
          }
          facingRef.current = 'user';
          try {
            await sender.replaceTrack(track);
          } catch (err) {
            track.stop();
            throw err;
          }
          stream.addTrack(track);
        } else if (existing && announcedPeerCamera === null) {
          // An older app keeps showing the last picture when video stops, so
          // send it black instead.
          existing.enabled = false;
        } else if (existing) {
          stream.removeTrack(existing);
          existing.stop();
          await sender.replaceTrack(null);
        }
        await groupRef.current?.setCamera(on ? (stream.getVideoTracks()[0] ?? null) : null);
        setLocalStream(new MediaStream(stream.getTracks()));
        updateCameraOn(on);
        announceCamera(on);
      } finally {
        cameraChangingRef.current = false;
      }
    },
    [announceCamera, announcedPeerCamera, updateCameraOn]
  );

  useEffect(() => {
    setAnnouncedPeerCamera(null);
    if (!callId) return;
    return onValue(ref(getRtdb(), `${callPath}/camera`), (snapshot) => {
      const cameras = snapshot.val() as Record<string, unknown> | null;
      const peer = Object.entries(cameras ?? {}).find(([key]) => key !== uid);
      // Hanging up removes the whole call, which says nothing about a camera.
      if (peer) setAnnouncedPeerCamera(peer[1] === true);
    });
  }, [callId, callPath, uid]);

  // Reset local media when the call identity changes. Do not delete RTDB
  // signaling here — React Strict Mode and incoming-UI remounts would wipe
  // the offer/answer/ICE the other side is still using.
  useEffect(() => {
    if (!callId) {
      setCallStatus('ended');
      setError(null);
      setLocalStream(null);
      setRemoteStream(null);
      return;
    }

    setCallStatus('ringing');
    setError(null);
    setRemoteStream(null);
    pendingSignalsRef.current = [];
    remoteReadyRef.current = false;
    answerAppliedRef.current = false;
    appliedIceRef.current = new Set();

    return () => {
      leaveGroup();
      if (peerRef.current) {
        peerRef.current.destroy();
        peerRef.current = null;
      }
      if (localStreamRef.current) {
        localStreamRef.current.getTracks().forEach((track) => track.stop());
        localStreamRef.current = null;
      }
      setLocalStream(null);
      setRemoteStream(null);
    };
  }, [callId, leaveGroup]);

  useEffect(() => {
    if (!isInitiator || !callId) return;

    const unsubscribeAnswer = onValue(answerRef, (snapshot) => {
      const answer = snapshot.val();
      if (!answer || answerAppliedRef.current) return;
      answerAppliedRef.current = true;
      queueOrApplySignal(answer, { isSdp: true });
    });

    const unsubscribeCandidates = onValue(ref(getRtdb(), `${callPath}/candidates`), (snapshot) => {
      const allCandidates = snapshot.val();
      if (!allCandidates || typeof allCandidates !== 'object') return;
      Object.entries(allCandidates as Record<string, unknown>).forEach(
        ([candidateUid, candidates]) => {
          if (candidateUid === uid) return;
          if (typeof candidates !== 'object' || candidates === null) return;
          Object.entries(candidates as Record<string, unknown>).forEach(([key, candidate]) => {
            const id = `${candidateUid}/${key}`;
            if (appliedIceRef.current.has(id)) return;
            appliedIceRef.current.add(id);
            queueOrApplySignal(candidate, { isSdp: false });
          });
        }
      );
    });

    return () => {
      unsubscribeAnswer();
      unsubscribeCandidates();
    };
  }, [answerRef, callPath, callId, isInitiator, queueOrApplySignal, uid]);

  useEffect(() => {
    return () => {
      if (peerRef.current) {
        peerRef.current.destroy();
      }
      if (localStreamRef.current) {
        localStreamRef.current.getTracks().forEach((track) => track.stop());
      }
    };
  }, []);

  return {
    startCall,
    answerCall,
    endCall,
    switchCamera,
    setCameraOn,
    cameraOn,
    peerCameraOn: announcedPeerCamera ?? callType === 'video',
    canSwitchVideo:
      callStatus === 'active' && (announcedPeerCamera !== null || callType === 'video'),
    localStream,
    remoteStream,
    people,
    callStatus,
    error,
  };
}

/**
 * Name the only people allowed to read or write this call's signaling. Must run
 * before the callSessions document is created: the callee may answer as soon as
 * that appears.
 */
export async function registerCallParticipants(callId: string, uids: string[]): Promise<void> {
  await set(
    ref(getRtdb(), `calls/${callId}/participants`),
    Object.fromEntries(uids.map((uid) => [uid, true]))
  );
}

export async function updateCallStatus(callId: string, status: CallStatus): Promise<void> {
  await update(ref(getRtdb(), `calls/${callId}`), { status });
}
