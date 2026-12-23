'use client';

import { useEffect, useRef, useState } from 'react';
import { collection, limit, onSnapshot, query, where } from 'firebase/firestore';
import {
  CallSession,
  getDb,
  useWebRTC,
  endCallSession,
  updateCallSession,
  isFreshIncomingCall,
} from '@familyline/shared';
import { Phone, PhoneOff, Video } from 'lucide-react';
import { useCallOver } from '@/lib/useCallOver';
import { useAuthContext } from '@/components/AuthProvider';
import { Avatar } from '@/components/Avatar';
import { CallControl } from '@/components/CallControl';
import { CallOverlay } from '@/components/CallOverlay';
import { playRingtone } from '@/lib/phoneTones';

/**
 * Global listener for incoming 1:1 / sequential family call rings.
 * Mount once inside AppShell so calls work on any page.
 */
export function IncomingCallManager() {
  const { firebaseUser } = useAuthContext();
  const [incoming, setIncoming] = useState<CallSession | null>(null);
  const [accepted, setAccepted] = useState<CallSession | null>(null);

  useEffect(() => {
    if (!firebaseUser?.uid) {
      setIncoming(null);
      setAccepted(null);
      return;
    }

    const uid = firebaseUser.uid;
    const q = query(
      collection(getDb(), 'callSessions'),
      where('receiverUid', '==', uid),
      limit(20)
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const now = Date.now();
        const sessions = snapshot.docs
          .map((d) => ({ id: d.id, ...d.data() }) as CallSession)
          .filter((session) =>
            isFreshIncomingCall({
              status: session.status,
              callerUid: session.callerUid,
              receiverUid: session.receiverUid,
              receiverUids: session.receiverUids,
              startedAt: session.startedAt,
              localUid: uid,
              nowMs: now,
            })
          )
          .sort((a, b) => (b.startedAt ?? 0) - (a.startedAt ?? 0));

        setIncoming(sessions[0] ?? null);
      },
      (err) => {
        console.error('[IncomingCallManager] listener failed:', err);
        setIncoming(null);
      }
    );

    return unsubscribe;
  }, [firebaseUser?.uid]);

  if (!firebaseUser) return null;

  // Keep the in-call overlay even after Firestore status leaves `ringing`.
  // Filtering the ringing query used to unmount this and delete RTDB signaling.
  if (accepted) {
    return (
      <ActiveIncomingCall
        session={accepted}
        uid={firebaseUser.uid}
        onEnd={() => {
          setAccepted(null);
          setIncoming(null);
        }}
      />
    );
  }

  if (!incoming) return null;

  return (
    <IncomingCallRingScreen
      session={incoming}
      onAccept={() => setAccepted(incoming)}
      onDecline={async () => {
        try {
          await endCallSession(incoming.id, 'skipped');
        } catch {
          // ignore
        }
        setIncoming(null);
      }}
    />
  );
}

function IncomingCallRingScreen({
  session,
  onAccept,
  onDecline,
}: {
  session: CallSession;
  onAccept: () => void;
  onDecline: () => void;
}) {
  const isFamily = Boolean(session.queueSessionId || session.sequentialFamilyCall);
  const Icon = session.type === 'video' ? Video : Phone;

  useEffect(() => playRingtone(), []);

  return (
    <div className="fixed inset-0 z-[110] flex flex-col bg-navy-dark text-white">
      {isFamily && (
        <div className="bg-accent/90 px-4 py-2 text-center text-sm font-medium">
          {session.callerName} is calling the whole family
        </div>
      )}
      <div className="flex flex-1 flex-col items-center justify-center px-6">
        <div className="mb-6 flex h-16 w-16 items-center justify-center rounded-full bg-white/10">
          <Icon className="h-8 w-8 animate-pulse" />
        </div>
        <Avatar name={session.callerName} size="xl" className="mb-4 bg-accent/20 text-white" />
        <h2 className="text-2xl font-bold">{session.callerName}</h2>
        <p className="mt-2 text-white/60">
          Incoming {session.type === 'video' ? 'video' : 'voice'} call…
        </p>
      </div>
      <div className="flex items-start justify-center gap-12 pb-14">
        <CallControl label="Decline" icon={PhoneOff} onClick={onDecline} tone="danger" />
        <CallControl label="Answer" icon={Icon} onClick={onAccept} tone="answer" />
      </div>
    </div>
  );
}

function ActiveIncomingCall({
  session,
  uid,
  onEnd,
}: {
  session: CallSession;
  uid: string;
  onEnd: () => void;
}) {
  const webrtc = useWebRTC({
    callId: session.id,
    uid,
    isInitiator: false,
    callType: session.type,
  });
  const startedRef = useRef(false);

  useCallOver(session.id, () => {
    if (webrtc.error) return;
    webrtc.endCall();
    onEnd();
  });

  useEffect(() => {
    if (startedRef.current) return;
    startedRef.current = true;
    void (async () => {
      try {
        await updateCallSession(session.id, {
          status: 'active',
          answeredAt: Date.now(),
        });
      } catch {
        // ignore
      }
      await webrtc.answerCall();
    })();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [session.id]);

  useEffect(() => {
    if (webrtc.callStatus === 'ended') {
      void endCallSession(session.id).catch(() => undefined);
      // With an error, stay open so the person can read why.
      if (!webrtc.error) onEnd();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [webrtc.callStatus, webrtc.error]);

  const handleEnd = () => {
    webrtc.endCall();
    void endCallSession(session.id).catch(() => undefined);
    onEnd();
  };

  return (
    <CallOverlay
      localStream={webrtc.localStream}
      remoteStream={webrtc.remoteStream}
      callStatus={webrtc.callStatus}
      error={webrtc.error}
      callType={session.type}
      participantName={session.callerName}
      isCallee
      onEndCall={handleEnd}
      onFlipCamera={() => void webrtc.switchCamera()}
      familyCallBanner={
        session.queueSessionId || session.sequentialFamilyCall
          ? `${session.callerName} is calling the whole family`
          : undefined
      }
    />
  );
}
