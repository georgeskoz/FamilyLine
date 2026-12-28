'use client';

import { useState, useRef, useEffect } from 'react';
import Link from 'next/link';
import { useParams } from 'next/navigation';
import { ArrowLeft, Camera, Image as ImageIcon, Video } from 'lucide-react';
import { collection, addDoc, doc, getDoc, updateDoc, increment } from 'firebase/firestore';
import { getDb, describeMediaFile, uploadMedia, useAlbumMedia, Album } from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';
import { useHiddenFromMe } from '@/components/Safety';
import { refuseOffensiveText } from '@/lib/contentFilter';
import { friendlyError } from '@/lib/friendlyError';

export default function AlbumPage() {
  const params = useParams();
  const albumId = params.albumId as string;
  const { firebaseUser, userProfile } = useAuthContext();
  const { media: all, loading, error } = useAlbumMedia(albumId);
  const { isBlocked, isHidden } = useHiddenFromMe();
  const media = all.filter((m) => !isBlocked(m.uploaderUid) && !isHidden(m.id));
  const [album, setAlbum] = useState<Album | null>(null);
  const [albumLoading, setAlbumLoading] = useState(true);
  const [uploading, setUploading] = useState(false);
  const [uploadError, setUploadError] = useState('');
  const [picked, setPicked] = useState<{
    file: File;
    previewUrl: string;
    kind: 'photo' | 'video';
    contentType: string;
  } | null>(null);
  const [caption, setCaption] = useState('');
  const fileInputRef = useRef<HTMLInputElement>(null);

  const chooseFile = (event: React.ChangeEvent<HTMLInputElement>) => {
    const chosen = event.target.files?.[0];
    event.target.value = '';
    if (!chosen) return;
    const media = describeMediaFile(chosen);
    if (!media) {
      setUploadError('Please choose a photo or a video.');
      return;
    }
    setUploadError('');
    setPicked({ file: chosen, previewUrl: URL.createObjectURL(chosen), ...media });
  };

  const clearPicked = () => {
    if (picked) URL.revokeObjectURL(picked.previewUrl);
    setPicked(null);
    setCaption('');
  };

  useEffect(() => {
    getDoc(doc(getDb(), 'albums', albumId)).then((snap) => {
      if (snap.exists()) {
        const data = snap.data();
        setAlbum({
          id: snap.id,
          groupId: String(data.groupId ?? ''),
          name: String(data.name ?? 'Album'),
          description: String(data.description ?? ''),
          coverUrl: String(data.coverUrl ?? ''),
          createdByUid: String(data.createdByUid ?? ''),
          createdByName: String(data.createdByName ?? ''),
          createdAt: Number(data.createdAt ?? 0),
          mediaCount: Number(data.mediaCount ?? 0),
        });
      }
      setAlbumLoading(false);
    });
  }, [albumId]);

  const handleUpload = async () => {
    if (!picked || !firebaseUser || !album) return;
    setUploadError('');
    const isPhoto = picked.kind === 'photo';
    setUploading(true);
    try {
      refuseOffensiveText(caption);
      const url = await uploadMedia(
        `gallery/${album.groupId}/${albumId}/${crypto.randomUUID()}`,
        picked.file,
        picked.contentType
      );

      await addDoc(collection(getDb(), 'media'), {
        albumId,
        groupId: album.groupId,
        uploaderUid: firebaseUser.uid,
        uploaderName: userProfile?.displayName ?? 'You',
        type: picked.kind,
        url,
        thumbnailUrl: isPhoto ? url : '',
        caption: caption.trim(),
        uploadedAt: Date.now(),
        flagged: false,
      });

      const albumRef = doc(getDb(), 'albums', albumId);
      const updates: Record<string, unknown> = { mediaCount: increment(1) };
      if (!album.coverUrl && isPhoto) {
        updates.coverUrl = url;
      }
      await updateDoc(albumRef, updates);

      clearPicked();
      setAlbum((prev) =>
        prev
          ? {
              ...prev,
              mediaCount: (prev.mediaCount ?? 0) + 1,
              coverUrl: prev.coverUrl || (isPhoto ? url : ''),
            }
          : prev
      );
    } catch (err) {
      console.error('[album] upload failed:', err);
      setUploadError(friendlyError(err, 'We couldn’t add that. Please try again.'));
    } finally {
      setUploading(false);
    }
  };

  return (
    <AuthGuard>
      <AppShell>
        <div className="mb-6">
          <Link
            href="/gallery"
            className="mb-4 inline-flex items-center gap-2 text-sm font-medium text-navy/70"
          >
            <ArrowLeft className="h-4 w-4" />
            Photo albums
          </Link>
          {albumLoading ? (
            <div className="h-8 w-48 animate-pulse rounded bg-navy/10" />
          ) : (
            <h1 className="text-xl font-bold text-navy">{album?.name ?? 'Album'}</h1>
          )}
        </div>

        <div className="mb-6 space-y-3">
          <input
            ref={fileInputRef}
            type="file"
            accept="image/*,video/*"
            className="hidden"
            onChange={chooseFile}
          />
          {picked ? (
            <div className="card space-y-4">
              {picked.kind === 'video' ? (
                <video
                  src={picked.previewUrl}
                  controls
                  playsInline
                  className="max-h-64 w-full rounded-xl bg-black"
                />
              ) : (
                // eslint-disable-next-line @next/next/no-img-element
                <img
                  src={picked.previewUrl}
                  alt="The photo you chose"
                  className="max-h-64 w-full rounded-xl object-contain"
                />
              )}
              <input
                type="text"
                value={caption}
                onChange={(e) => setCaption(e.target.value)}
                aria-label="Say something about it"
                placeholder="Say something about it (optional)"
                className="input-field"
                disabled={uploading}
              />
              <div className="flex gap-3">
                <button
                  type="button"
                  onClick={clearPicked}
                  disabled={uploading}
                  className="btn-secondary flex-1"
                >
                  Cancel
                </button>
                <button
                  type="button"
                  onClick={() => void handleUpload()}
                  disabled={uploading}
                  className="btn-primary flex-1"
                >
                  {uploading ? 'Adding…' : 'Add to album'}
                </button>
              </div>
            </div>
          ) : (
            <button
              type="button"
              disabled={!album}
              onClick={() => fileInputRef.current?.click()}
              className="btn-primary w-full"
            >
              <Camera className="h-5 w-5" />
              Add a photo or video
            </button>
          )}
          {uploadError && (
            <p className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700" role="alert">
              {uploadError}
            </p>
          )}
        </div>

        {loading ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
          </div>
        ) : error ? (
          <div className="card py-8 text-center text-sm text-red-600">{error}</div>
        ) : media.length === 0 ? (
          <div className="card py-10 text-center">
            <ImageIcon className="mx-auto mb-3 h-12 w-12 text-navy/20" />
            <p className="text-navy/60">This album is empty. Add the first photo or video.</p>
          </div>
        ) : (
          <div className="grid grid-cols-2 gap-3">
            {media.map((item) => (
              <Link
                key={item.id}
                href={`/gallery/${albumId}/${item.id}`}
                className="overflow-hidden rounded-xl border border-navy/10 bg-white"
              >
                <div className="relative aspect-square bg-warm-cream">
                  {item.type === 'video' ? (
                    <>
                      <video src={item.url} className="h-full w-full object-cover" muted />
                      <Video className="absolute bottom-2 right-2 h-5 w-5 text-white drop-shadow" />
                    </>
                  ) : (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img
                      src={item.thumbnailUrl || item.url}
                      alt=""
                      className="h-full w-full object-cover"
                    />
                  )}
                </div>
                {item.caption && (
                  <p className="truncate px-3 py-2 text-sm text-navy/70">{item.caption}</p>
                )}
              </Link>
            ))}
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}
