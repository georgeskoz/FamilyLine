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
import { useAuthContext } from '@/components/AuthProvider';
import { Avatar } from '@/components/Avatar';
import { CallOverlay } from '@/components/CallOverlay';
import { useCallOver } from '@/lib/useCallOver';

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

  useEffect(() => {
    let ctx: AudioContext | null = null;
    const ding = () => {
      try {
        ctx = ctx ?? new AudioContext();
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.value = 880;
        gain.gain.value = 0.08;
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start();
        osc.stop(ctx.currentTime + 0.18);
      } catch {
        // Autoplay may be blocked until a user gesture.
      }
    };
    ding();
    const interval = window.setInterval(ding, 2000);
    return () => {
      window.clearInterval(interval);
      void ctx?.close();
    };
  }, []);

  return (
    <div className="fixed inset-0 z-[110] flex flex-col bg-navy-dark text-white">
      {isFamily && (
        <div className="bg-accent/90 px-4 py-2 text-center text-sm font-medium">
          Family Call — {session.callerName} is calling the family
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
      <div className="flex items-center justify-center gap-10 pb-14">
        <button
          type="button"
          onClick={onDecline}
          className="flex h-16 w-16 items-center justify-center rounded-full bg-red-500"
          aria-label="Decline"
        >
          <PhoneOff className="h-7 w-7" />
        </button>
        <button
          type="button"
          onClick={onAccept}
          className="flex h-16 w-16 items-center justify-center rounded-full bg-emerald-500"
          aria-label="Answer"
        >
          <Phone className="h-7 w-7" />
        </button>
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
      onEnd();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [webrtc.callStatus]);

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
      callType={session.type}
      participantName={session.callerName}
      isCallee
      onEndCall={handleEnd}
      onFlipCamera={() => void webrtc.switchCamera()}
      familyCallBanner={
        session.queueSessionId || session.sequentialFamilyCall
          ? `Family Call — ${session.callerName} is calling the family`
          : undefined
      }
    />
  );
}
