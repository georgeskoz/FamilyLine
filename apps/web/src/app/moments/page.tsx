'use client';

import { useState, useEffect, useRef } from 'react';
import { Mic, Square, Camera, Plus } from 'lucide-react';
import {
  collection,
  query,
  where,
  orderBy,
  onSnapshot,
  addDoc,
} from 'firebase/firestore';
import {
  getDb,
  pickRecorderMimeType,
  uploadMedia,
  Moment,
  formatRelativeTime,
  MAX_MOMENT_DURATION_SECONDS,
  useFamilyGroups,
} from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';
import { AnnouncementsSection } from '@/components/announcements/AnnouncementsSection';

export default function MomentsPage() {
  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const { groups } = useFamilyGroups(firebaseUser?.uid, authReady);
  const [activeGroupId, setActiveGroupId] = useState('');
  const [moments, setMoments] = useState<Moment[]>([]);
  const [loading, setLoading] = useState(true);
  const [recording, setRecording] = useState(false);
  const [recordType, setRecordType] = useState<'voice' | 'video'>('voice');
  const [recordSeconds, setRecordSeconds] = useState(0);
  const [saving, setSaving] = useState(false);
  const [filter, setFilter] = useState<'all' | 'voice' | 'video'>('all');
  const mediaRecorderRef = useRef<MediaRecorder | null>(null);
  const chunksRef = useRef<Blob[]>([]);
  const timerRef = useRef<NodeJS.Timeout | null>(null);
  const videoPreviewRef = useRef<HTMLVideoElement>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const recordStartedAtRef = useRef(0);

  useEffect(() => {
    if (groups.length > 0 && !activeGroupId) {
      setActiveGroupId(groups[0].id);
    }
  }, [groups, activeGroupId]);

  useEffect(() => {
    if (!activeGroupId) {
      setMoments([]);
      setLoading(false);
      return;
    }

    const q = query(
      collection(getDb(), 'moments'),
      where('groupId', '==', activeGroupId),
      orderBy('createdAt', 'desc')
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        setMoments(
          snapshot.docs.map((docSnap) => ({
            id: docSnap.id,
            ...docSnap.data(),
          })) as Moment[]
        );
        setLoading(false);
      },
      (err) => {
        console.error('[moments] listener failed:', err);
        setMoments([]);
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [activeGroupId]);

  // The preview element only exists while recording, so attach once it renders.
  useEffect(() => {
    if (recording && recordType === 'video' && videoPreviewRef.current) {
      videoPreviewRef.current.srcObject = streamRef.current;
    }
  }, [recording, recordType]);

  const startRecording = async (type: 'voice' | 'video') => {
    try {
      setRecordType(type);
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: true,
        video: type === 'video',
      });
      streamRef.current = stream;

      const recorder = new MediaRecorder(stream, { mimeType: pickRecorderMimeType(type) });
      chunksRef.current = [];
      recorder.ondataavailable = (e) => {
        if (e.data.size > 0) chunksRef.current.push(e.data);
      };
      recorder.onstop = () => void handleRecordingComplete(type, recorder.mimeType);
      recorder.start(100);
      mediaRecorderRef.current = recorder;
      recordStartedAtRef.current = Date.now();
      setRecording(true);
      setRecordSeconds(0);

      timerRef.current = setInterval(() => {
        setRecordSeconds((s) => {
          if (s >= MAX_MOMENT_DURATION_SECONDS - 1) {
            stopRecording();
            return MAX_MOMENT_DURATION_SECONDS;
          }
          return s + 1;
        });
      }, 1000);
    } catch {
      alert('Could not access microphone or camera. Please check permissions.');
    }
  };

  const stopRecording = () => {
    if (timerRef.current) clearInterval(timerRef.current);
    if (mediaRecorderRef.current?.state === 'recording') {
      mediaRecorderRef.current.stop();
    }
    if (streamRef.current) {
      streamRef.current.getTracks().forEach((t) => t.stop());
      streamRef.current = null;
    }
    setRecording(false);
  };

  const handleRecordingComplete = async (type: 'voice' | 'video', recorderType: string) => {
    if (!firebaseUser || !activeGroupId || chunksRef.current.length === 0) return;

    const duration = Math.min(
      MAX_MOMENT_DURATION_SECONDS,
      Math.max(1, Math.round((Date.now() - recordStartedAtRef.current) / 1000))
    );
    const mimeType = recorderType || (type === 'video' ? 'video/webm' : 'audio/webm');
    const blob = new Blob(chunksRef.current, { type: mimeType });

    setSaving(true);
    try {
      const url = await uploadMedia(
        `moments/${activeGroupId}/${firebaseUser.uid}/${crypto.randomUUID()}`,
        blob,
        mimeType
      );
      await addDoc(collection(getDb(), 'moments'), {
        groupId: activeGroupId,
        senderUid: firebaseUser.uid,
        senderName: userProfile?.displayName ?? 'You',
        type,
        url,
        duration,
        createdAt: Date.now(),
      });
    } catch (err) {
      alert(err instanceof Error ? err.message : 'Could not share this moment.');
    } finally {
      setSaving(false);
      setRecordSeconds(0);
    }
  };

  const filteredMoments = moments.filter((m) => {
    if (filter === 'all') return true;
    return m.type === filter;
  });

  return (
    <AuthGuard>
      <AppShell hideHeader>
        <div className="mb-6 flex items-start justify-between gap-3">
          <div>
            <p className="text-xs font-bold uppercase tracking-wider text-navy/50">Our Moments</p>
            <h1 className="text-2xl font-bold text-navy">Digital Hearth</h1>
          </div>
          {saving && <p className="text-sm text-navy/60">Sharing...</p>}
          {!recording && !saving && (
            <div className="flex shrink-0 gap-2">
              <button
                type="button"
                onClick={() => startRecording('voice')}
                className="btn-secondary px-3 py-2 text-sm"
              >
                <Mic className="h-4 w-4" />
              </button>
              <button
                type="button"
                onClick={() => startRecording('video')}
                className="btn-navy gap-2 px-4 py-2 text-sm"
              >
                <Plus className="h-4 w-4" />
                Add New
              </button>
            </div>
          )}
        </div>

        {groups.length > 1 && (
          <select
            value={activeGroupId}
            onChange={(e) => setActiveGroupId(e.target.value)}
            className="input-field mb-4"
          >
            {groups.map((g) => (
              <option key={g.id} value={g.id}>
                {g.name}
              </option>
            ))}
          </select>
        )}

        {activeGroupId && firebaseUser && (
          <AnnouncementsSection
            groupId={activeGroupId}
            groupName={groups.find((g) => g.id === activeGroupId)?.name ?? ''}
            authorUid={firebaseUser.uid}
            authorName={userProfile?.displayName ?? 'You'}
          />
        )}

        <div className="mb-6 flex gap-2 overflow-x-auto pb-1">
          {(
            [
              ['all', 'All Memories'],
              ['video', 'Video Moments'],
              ['voice', 'Voice Notes'],
            ] as const
          ).map(([key, label]) => (
            <button
              key={key}
              type="button"
              onClick={() => setFilter(key)}
              className={`shrink-0 rounded-full px-4 py-2 text-sm font-semibold transition ${
                filter === key
                  ? 'bg-brand text-white'
                  : 'bg-white text-navy/60 ring-1 ring-navy/10'
              }`}
            >
              {label}
            </button>
          ))}
        </div>

        {recording && (
          <div className="card mb-6 space-y-4 text-center">
            {recordType === 'video' && (
              <video
                ref={videoPreviewRef}
                autoPlay
                muted
                playsInline
                className="mx-auto h-48 w-full rounded-xl object-cover"
              />
            )}
            <div className="flex items-center justify-center gap-2">
              <span className="h-3 w-3 animate-pulse rounded-full bg-red-500" />
              <span className="text-lg font-mono font-semibold text-navy">
                {recordSeconds}s / {MAX_MOMENT_DURATION_SECONDS}s
              </span>
            </div>
            <button type="button" onClick={stopRecording} className="btn-navy mx-auto flex items-center gap-2">
              <Square className="h-5 w-5" />
              Stop Recording
            </button>
          </div>
        )}

        {loading ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-brand" />
          </div>
        ) : filteredMoments.length === 0 ? (
          <div className="card py-10 text-center">
            <Camera className="mx-auto mb-3 h-12 w-12 text-navy/20" />
            <p className="text-navy/60">No moments yet. Be the first to share!</p>
          </div>
        ) : (
          <div className="space-y-4">
            {filteredMoments.map((moment, index) => (
              <div
                key={moment.id}
                className={`overflow-hidden rounded-2xl bg-white shadow-sm ring-1 ring-navy/10 ${
                  index === 0 && moment.type === 'video' ? '' : ''
                }`}
              >
                {moment.type === 'video' ? (
                  <div className="relative">
                    <video src={moment.url} controls className="aspect-video w-full object-cover" />
                    <div className="absolute bottom-0 left-0 right-0 bg-gradient-to-t from-black/70 to-transparent p-4">
                      <p className="font-semibold text-white">
                        {moment.senderName}&apos;s moment
                      </p>
                      <p className="text-xs text-white/70">
                        Shared · {formatRelativeTime(moment.createdAt)}
                      </p>
                    </div>
                  </div>
                ) : moment.type === 'photo' ? (
                  <div>
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img
                      src={moment.url}
                      alt={`Photo shared by ${moment.senderName}`}
                      className="max-h-[70vh] w-full object-contain"
                    />
                    <div className="p-4">
                      <p className="font-semibold text-navy">{moment.senderName}</p>
                      <p className="text-sm text-navy/50">
                        Photo · {formatRelativeTime(moment.createdAt)}
                      </p>
                    </div>
                  </div>
                ) : (
                  <div className="p-4">
                    <div className="mb-3 flex items-center justify-between">
                      <div>
                        <p className="font-semibold text-navy">{moment.senderName}</p>
                        <p className="text-sm text-navy/50">
                          Voice note · {formatRelativeTime(moment.createdAt)}
                        </p>
                      </div>
                      <Mic className="h-5 w-5 text-brand" />
                    </div>
                    <audio src={moment.url} controls className="w-full" />
                  </div>
                )}
              </div>
            ))}
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}
