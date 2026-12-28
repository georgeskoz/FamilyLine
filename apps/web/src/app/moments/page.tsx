'use client';

import { useState, useEffect, useRef, type ChangeEvent } from 'react';
import { Camera, Image as ImageIcon, Mic, Video } from 'lucide-react';
import { collection, query, where, orderBy, onSnapshot, addDoc } from 'firebase/firestore';
import {
  getDb,
  describeMediaFile,
  pickRecorderMimeType,
  uploadMedia,
  Moment,
  formatRelativeTime,
  MAX_MOMENT_DURATION_SECONDS,
  useFamilyGroups,
  isUserMinor,
} from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';
import { SafetyMenu, useHiddenFromMe } from '@/components/Safety';
import { friendlyError } from '@/lib/friendlyError';
import { AnnouncementsSection } from '@/components/announcements/AnnouncementsSection';
import { PublicNews } from '@/components/announcements/PublicNews';

const MOMENT_LABELS: Record<Moment['type'], string> = {
  photo: 'Photo',
  video: 'Video',
  voice: 'Voice note',
};

export default function MomentsPage() {
  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const { groups } = useFamilyGroups(firebaseUser?.uid, authReady);
  const { isBlocked, isHidden } = useHiddenFromMe();
  // People under 18 can't post to everyone or see news from other families.
  const canUsePublicNews = !!userProfile && !isUserMinor(userProfile);
  const [activeGroupId, setActiveGroupId] = useState('');
  const [moments, setMoments] = useState<Moment[]>([]);
  const [loading, setLoading] = useState(true);
  const [recording, setRecording] = useState(false);
  const [recordType, setRecordType] = useState<'voice' | 'video'>('voice');
  const [recordSeconds, setRecordSeconds] = useState(0);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [filter, setFilter] = useState<'all' | Moment['type']>('all');
  const mediaRecorderRef = useRef<MediaRecorder | null>(null);
  const chunksRef = useRef<Blob[]>([]);
  const timerRef = useRef<NodeJS.Timeout | null>(null);
  const videoPreviewRef = useRef<HTMLVideoElement>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const recordStartedAtRef = useRef(0);
  const discardRef = useRef(false);
  const photoInputRef = useRef<HTMLInputElement>(null);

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
    setError('');
    discardRef.current = false;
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
      setError(
        type === 'video'
          ? 'We can’t use your camera and microphone. Allow them for this website, then try again.'
          : 'We can’t use your microphone. Allow it for this website, then try again.'
      );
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

  const cancelRecording = () => {
    discardRef.current = true;
    stopRecording();
  };

  const handleRecordingComplete = async (type: 'voice' | 'video', recorderType: string) => {
    if (discardRef.current || chunksRef.current.length === 0) return;

    const duration = Math.min(
      MAX_MOMENT_DURATION_SECONDS,
      Math.max(1, Math.round((Date.now() - recordStartedAtRef.current) / 1000))
    );
    const mimeType = recorderType || (type === 'video' ? 'video/webm' : 'audio/webm');
    const blob = new Blob(chunksRef.current, { type: mimeType });

    await share(type, blob, mimeType, duration);
  };

  const handlePhoto = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (!file) return;
    const picked = describeMediaFile(file);
    if (picked?.kind !== 'photo') {
      setError('Please choose a photo.');
      return;
    }
    void share('photo', file, picked.contentType, 0);
  };

  const share = async (type: Moment['type'], data: Blob, mimeType: string, duration: number) => {
    if (!firebaseUser || !activeGroupId) return;
    setSaving(true);
    setError('');
    try {
      const url = await uploadMedia(
        `moments/${activeGroupId}/${firebaseUser.uid}/${crypto.randomUUID()}`,
        data,
        mimeType
      );
      await addDoc(collection(getDb(), 'moments'), {
        groupId: activeGroupId,
        senderUid: firebaseUser.uid,
        senderName: userProfile?.displayName ?? 'Family member',
        type,
        url,
        duration,
        createdAt: Date.now(),
      });
    } catch (err) {
      console.error('[moments] share failed:', err);
      setError(friendlyError(err, 'We couldn’t share that. Please try again.'));
    } finally {
      setSaving(false);
      setRecordSeconds(0);
    }
  };

  const visibleMoments = moments.filter((m) => !isBlocked(m.senderUid) && !isHidden(m.id));
  const filteredMoments = visibleMoments.filter((m) => filter === 'all' || m.type === filter);

  return (
    <AuthGuard>
      <AppShell hideHeader>
        <h1 className="mb-4 text-2xl font-bold text-navy">Moments</h1>

        {groups.length > 1 && (
          <select
            aria-label="Which family"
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
            canPostPublicly={canUsePublicNews}
          />
        )}

        {activeGroupId && firebaseUser && canUsePublicNews && (
          <PublicNews groups={groups} />
        )}

        <h2 className="mb-3 text-lg font-extrabold text-navy">Photos, videos and voice notes</h2>

        {!activeGroupId && !loading && (
          <p className="card mb-6 text-center text-navy/70">
            Join or start a family on the Home page, then share moments with them here.
          </p>
        )}

        {activeGroupId && !recording && (
          <div className="mb-6 grid grid-cols-3 gap-2">
            <input
              ref={photoInputRef}
              type="file"
              accept="image/*"
              className="hidden"
              onChange={handlePhoto}
            />
            {(
              [
                ['Add a photo', ImageIcon, () => photoInputRef.current?.click()],
                ['Record a video', Video, () => void startRecording('video')],
                ['Record your voice', Mic, () => void startRecording('voice')],
              ] as const
            ).map(([label, Icon, onClick]) => (
              <button
                key={label}
                type="button"
                onClick={onClick}
                disabled={saving}
                className="flex min-h-[5.5rem] flex-col items-center justify-center gap-2 rounded-xl border border-navy/10 bg-white p-2 text-sm font-semibold text-navy hover:bg-warm-cream disabled:opacity-50"
              >
                <Icon className="h-6 w-6 text-brand" aria-hidden />
                {label}
              </button>
            ))}
          </div>
        )}

        {saving && (
          <p className="mb-4 text-center text-navy/70" role="status">
            Sharing with your family…
          </p>
        )}
        {error && (
          <p className="mb-4 rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700" role="alert">
            {error}
          </p>
        )}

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
              <span className="text-lg font-semibold text-navy">
                Recording · {MAX_MOMENT_DURATION_SECONDS - recordSeconds} seconds left
              </span>
            </div>
            <div className="flex justify-center gap-3">
              <button type="button" onClick={cancelRecording} className="btn-secondary">
                Cancel
              </button>
              <button type="button" onClick={stopRecording} className="btn-primary">
                Stop and share
              </button>
            </div>
          </div>
        )}

        {visibleMoments.length > 3 && (
          <div className="mb-6 flex gap-2 overflow-x-auto pb-1">
            {(
              [
                ['all', 'All'],
                ['photo', 'Photos'],
                ['video', 'Videos'],
                ['voice', 'Voice notes'],
              ] as const
            ).map(([key, label]) => (
              <button
                key={key}
                type="button"
                onClick={() => setFilter(key)}
                aria-pressed={filter === key}
                className={`min-h-touch shrink-0 rounded-full px-4 py-2 text-sm font-semibold transition ${
                  filter === key
                    ? 'bg-brand text-white'
                    : 'bg-white text-navy/60 ring-1 ring-navy/10'
                }`}
              >
                {label}
              </button>
            ))}
          </div>
        )}

        {loading ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-brand" />
          </div>
        ) : filteredMoments.length === 0 ? (
          activeGroupId && (
            <div className="card py-10 text-center">
              <Camera className="mx-auto mb-3 h-12 w-12 text-navy/20" />
              <p className="text-navy/70">Nothing here yet. Add the first photo.</p>
            </div>
          )
        ) : (
          <div className="space-y-4">
            {filteredMoments.map((moment) => (
              <div
                key={moment.id}
                className="rounded-2xl bg-white shadow-sm ring-1 ring-navy/10"
              >
                {moment.type === 'video' && (
                  <video
                    src={moment.url}
                    controls
                    className="aspect-video w-full rounded-t-2xl object-cover"
                  />
                )}
                {moment.type === 'photo' && (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={moment.url}
                    alt={`Photo shared by ${moment.senderName}`}
                    className="max-h-[70vh] w-full rounded-t-2xl object-contain"
                  />
                )}
                <div className="flex items-center justify-between gap-2 py-3 pl-4 pr-2">
                  <div>
                    <p className="font-semibold text-navy">{moment.senderName}</p>
                    <p className="text-sm text-navy/60">
                      {MOMENT_LABELS[moment.type]} · {formatRelativeTime(moment.createdAt)}
                    </p>
                  </div>
                  <SafetyMenu
                    target={{
                      targetType: 'moment',
                      targetId: moment.id,
                      reportedUid: moment.senderUid,
                      reportedName: moment.senderName,
                      groupId: moment.groupId,
                      mediaUrl: moment.url,
                      mediaType: moment.type,
                    }}
                  />
                </div>
                {moment.type === 'voice' && (
                  <div className="px-4 pb-4">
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
