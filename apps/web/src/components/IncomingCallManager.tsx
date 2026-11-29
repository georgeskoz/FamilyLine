'use client';

import { useEffect, useRef, useState } from 'react';
import {
  collection,
  limit,
  onSnapshot,
  query,
  where,
} from 'firebase/firestore';
import {
  CallSession,
  getDb,
  useWebRTC,
  endCallSession,
  updateCallSession,
} from '@familyline/shared';
import { Phone, PhoneOff, Video } from 'lucide-react';
import { useAuthContext } from '@/components/AuthProvider';
import { Avatar } from '@/components/Avatar';
import { CallOverlay } from '@/components/CallOverlay';

/**
 * Global listener for incoming 1:1 / sequential family call rings.
 * Mount once inside AppShell so calls work on any page.
 */
export function IncomingCallManager() {
  const { firebaseUser } = useAuthContext();
  const [incoming, setIncoming] = useState<CallSession | null>(null);
  const [acceptedId, setAcceptedId] = useState<string | null>(null);

  useEffect(() => {
    if (!firebaseUser?.uid) {
      setIncoming(null);
      setAcceptedId(null);
      return;
    }

    const q = query(
      collection(getDb(), 'callSessions'),
      where('receiverUid', '==', firebaseUser.uid),
      where('status', '==', 'ringing'),
      limit(5)
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const sessions = snapshot.docs
          .map((d) => ({ id: d.id, ...d.data() }) as CallSession)
          .sort((a, b) => (b.startedAt ?? 0) - (a.startedAt ?? 0));

        if (acceptedId) {
          const stillThere = sessions.find((s) => s.id === acceptedId);
          if (stillThere) {
            setIncoming(stillThere);
            return;
          }
        }

        setIncoming(sessions[0] ?? null);
      },
      (err) => {
        console.error('[IncomingCallManager] listener failed:', err);
        setIncoming(null);
      }
    );

    return unsubscribe;
  }, [firebaseUser?.uid, acceptedId]);

  if (!firebaseUser) return null;

  if (acceptedId && incoming?.id === acceptedId) {
    return (
      <ActiveIncomingCall
        session={incoming}
        uid={firebaseUser.uid}
        onEnd={() => {
          setAcceptedId(null);
          setIncoming(null);
        }}
      />
    );
  }

  if (!incoming || acceptedId) return null;

  return (
    <IncomingCallRingScreen
      session={incoming}
      onAccept={() => setAcceptedId(incoming.id)}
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
