'use client';

import { useState, useEffect, useRef, useCallback } from 'react';
import Peer from 'simple-peer';
import { ref, set, onValue, push, remove, update } from 'firebase/database';
import { getRtdb } from './firebaseConfig';
import { STUN_SERVERS } from './constants';
import { CallStatus, CallType } from './types';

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
  localStream: MediaStream | null;
  remoteStream: MediaStream | null;
  callStatus: CallStatus;
  error: string | null;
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

  const peerRef = useRef<Peer.Instance | null>(null);
  const localStreamRef = useRef<MediaStream | null>(null);
  const facingRef = useRef<'user' | 'environment'>('user');

  const callPath = `calls/${callId}`;
  const offerRef = ref(getRtdb(), `${callPath}/offer`);
  const answerRef = ref(getRtdb(), `${callPath}/answer`);
  const candidatesRef = ref(getRtdb(), `${callPath}/candidates/${uid}`);

  const getMediaStream = useCallback(async (): Promise<MediaStream> => {
    const constraints: MediaStreamConstraints = {
      audio: true,
      video: callType === 'video' ? { facingMode: 'user' } : false,
    };
    return navigator.mediaDevices.getUserMedia(constraints);
  }, [callType]);

  const createPeer = useCallback(
    (initiator: boolean, stream: MediaStream): Peer.Instance => {
      const peer = new Peer({
        initiator,
        trickle: true,
        stream,
        config: { iceServers: STUN_SERVERS },
      });

      peer.on('signal', async (data) => {
        const signalData = JSON.stringify(data);
        if (initiator) {
          if (data.type === 'offer') {
            await set(offerRef, signalData);
          }
        } else {
          if (data.type === 'answer') {
            await set(answerRef, signalData);
          }
        }
        if ('candidate' in data && data.candidate) {
          const candidateRef = push(ref(getRtdb(), `${callPath}/candidates/${uid}`));
          await set(candidateRef, signalData);
        }
      });

      peer.on('stream', (remote) => {
        setRemoteStream(remote);
        setCallStatus('active');
      });

      peer.on('connect', () => {
        setCallStatus('active');
      });

      peer.on('close', () => {
        setCallStatus('ended');
      });

      peer.on('error', (err) => {
        setError(err.message);
        setCallStatus('ended');
      });

      return peer;
    },
    [callPath, offerRef, answerRef, uid]
  );

  const cleanup = useCallback(async () => {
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
    try {
      await remove(ref(getRtdb(), callPath));
    } catch {
      // RTDB path may already be removed
    }
  }, [callPath]);

  const startCall = useCallback(async () => {
    if (!callId) return;
    try {
      setError(null);
      setCallStatus('ringing');
      const stream = await getMediaStream();
      localStreamRef.current = stream;
      setLocalStream(stream);

      const peer = createPeer(true, stream);
      peerRef.current = peer;

      await set(ref(getRtdb(), `${callPath}/status`), {
        callerUid: uid,
        status: 'ringing',
        createdAt: Date.now(),
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Failed to start call';
      setError(message);
      setCallStatus('ended');
    }
  }, [callId, callPath, createPeer, getMediaStream, uid]);

  const answerCall = useCallback(async () => {
    if (!callId) return;
    try {
      setError(null);
      setCallStatus('ringing');
      const stream = await getMediaStream();
      localStreamRef.current = stream;
      setLocalStream(stream);

      const peer = createPeer(false, stream);
      peerRef.current = peer;

      const offerUnsub = onValue(offerRef, (snapshot) => {
        const offer = snapshot.val();
        if (offer && peerRef.current && !peerRef.current.destroyed) {
          try {
            peerRef.current.signal(JSON.parse(offer));
          } catch {
            // Invalid signal payload — wait for next update
          }
        }
      });

      const candidatesUnsub = onValue(
        ref(getRtdb(), `${callPath}/candidates`),
        (snapshot) => {
          const allCandidates = snapshot.val();
          if (!allCandidates || !peerRef.current) return;
          Object.entries(allCandidates).forEach(([candidateUid, candidates]) => {
            if (candidateUid === uid) return;
            if (typeof candidates === 'object' && candidates !== null) {
              Object.values(candidates).forEach((candidate) => {
                if (typeof candidate === 'string' && peerRef.current && !peerRef.current.destroyed) {
                  try {
                    peerRef.current.signal(JSON.parse(candidate));
                  } catch {
                    // ignore malformed ICE
                  }
                }
              });
            }
          });
        }
      );

      peer.on('close', () => {
        offerUnsub();
        candidatesUnsub();
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Failed to answer call';
      setError(message);
      setCallStatus('ended');
    }
  }, [callId, callPath, createPeer, getMediaStream, offerRef, uid]);

  const endCall = useCallback(() => {
    setCallStatus('ended');
    void cleanup();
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
    const pc = (peerRef.current as unknown as { _pc?: RTCPeerConnection } | null)?._pc;
    const sender = pc?.getSenders().find((item) => item.track === old || item.track?.kind === 'video');
    if (old) {
      stream.removeTrack(old);
      old.stop();
    }
    stream.addTrack(newTrack);
    if (sender) await sender.replaceTrack(newTrack);
    facingRef.current = next;
    setLocalStream(new MediaStream(stream.getTracks()));
  }, []);

  // Reset and clean up when the call identity changes (sequential family calls).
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

    return () => {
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
      void remove(ref(getRtdb(), `calls/${callId}`)).catch(() => undefined);
    };
  }, [callId]);

  useEffect(() => {
    if (!isInitiator || !callId) return;

    const unsubscribeAnswer = onValue(answerRef, (snapshot) => {
      const answer = snapshot.val();
      if (answer && peerRef.current && !peerRef.current.destroyed) {
        peerRef.current.signal(JSON.parse(answer));
      }
    });

    const unsubscribeCandidates = onValue(
      ref(getRtdb(), `${callPath}/candidates`),
      (snapshot) => {
        const allCandidates = snapshot.val();
        if (!allCandidates || !peerRef.current) return;
        Object.entries(allCandidates).forEach(([candidateUid, candidates]) => {
          if (candidateUid === uid) return;
          if (typeof candidates === 'object' && candidates !== null) {
            Object.values(candidates).forEach((candidate) => {
              if (typeof candidate === 'string' && peerRef.current && !peerRef.current.destroyed) {
                peerRef.current.signal(JSON.parse(candidate));
              }
            });
          }
        });
      }
    );

    return () => {
      unsubscribeAnswer();
      unsubscribeCandidates();
    };
  }, [answerRef, callPath, callId, isInitiator, uid]);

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
    localStream,
    remoteStream,
    callStatus,
    error,
  };
}

export async function createCallSession(
  callId: string,
  callerUid: string,
  receiverUids: string[],
  callType: CallType
): Promise<void> {
  await set(ref(getRtdb(), `calls/${callId}`), {
    callerUid,
    receiverUids,
    type: callType,
    status: 'ringing',
    createdAt: Date.now(),
  });
}

export async function updateCallStatus(
  callId: string,
  status: CallStatus
): Promise<void> {
  await update(ref(getRtdb(), `calls/${callId}`), { status });
}
