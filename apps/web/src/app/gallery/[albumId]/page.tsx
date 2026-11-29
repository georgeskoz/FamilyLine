'use client';

import { useState, useRef, useEffect } from 'react';
import Link from 'next/link';
import { useParams } from 'next/navigation';
import { ArrowLeft, Camera, Image as ImageIcon, Video } from 'lucide-react';
import {
  collection,
  addDoc,
  doc,
  getDoc,
  updateDoc,
  increment,
} from 'firebase/firestore';
import { ref, uploadBytes, getDownloadURL } from 'firebase/storage';
import {
  getDb,
  getStorageInstance,
  useAlbumMedia,
  Album,
} from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';

export default function AlbumPage() {
  const params = useParams();
  const albumId = params.albumId as string;
  const { firebaseUser, userProfile } = useAuthContext();
  const { media, loading, error } = useAlbumMedia(albumId);
  const [album, setAlbum] = useState<Album | null>(null);
  const [albumLoading, setAlbumLoading] = useState(true);
  const [uploading, setUploading] = useState(false);
  const [caption, setCaption] = useState('');
  const fileInputRef = useRef<HTMLInputElement>(null);

  const openPicker = (accept: string, capture?: 'user') => {
    const input = fileInputRef.current;
    if (!input) return;
    input.accept = accept;
    if (capture) input.setAttribute('capture', capture);
    else input.removeAttribute('capture');
    input.click();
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

  const handleUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file || !firebaseUser || !album) return;

    const isVideo = file.type.startsWith('video/');
    setUploading(true);
    try {
      const ext = file.name.split('.').pop() ?? (isVideo ? 'mp4' : 'jpg');
      const path = `gallery/${album.groupId}/${albumId}/${Date.now()}.${ext}`;
      const storageRef = ref(getStorageInstance(), path);
      await uploadBytes(storageRef, file);
      const url = await getDownloadURL(storageRef);

      await addDoc(collection(getDb(), 'media'), {
        albumId,
        groupId: album.groupId,
        uploaderUid: firebaseUser.uid,
        uploaderName: userProfile?.displayName ?? 'You',
        type: isVideo ? 'video' : 'photo',
        url,
        thumbnailUrl: url,
        caption: caption.trim(),
        uploadedAt: Date.now(),
        flagged: false,
      });

      const albumRef = doc(getDb(), 'albums', albumId);
      const updates: Record<string, unknown> = { mediaCount: increment(1) };
      if (!album.coverUrl) {
        updates.coverUrl = url;
      }
      await updateDoc(albumRef, updates);

      setCaption('');
      setAlbum((prev) =>
        prev
          ? {
              ...prev,
              mediaCount: (prev.mediaCount ?? 0) + 1,
              coverUrl: prev.coverUrl || url,
            }
          : prev
      );
    } catch (err) {
      alert(err instanceof Error ? err.message : 'Upload failed');
    } finally {
      setUploading(false);
    }
  };

  return (
    <AuthGuard>
      <AppShell>
        <div className="mb-6">
          <Link href="/gallery" className="mb-4 inline-flex items-center gap-2 text-sm font-medium text-navy/70">
            <ArrowLeft className="h-4 w-4" />
            All Albums
          </Link>
          {albumLoading ? (
            <div className="h-8 w-48 animate-pulse rounded bg-navy/10" />
          ) : (
            <h1 className="text-xl font-bold text-navy">{album?.name ?? 'Album'}</h1>
          )}
        </div>

        <div className="card mb-6 space-y-4">
          <input
            type="text"
            value={caption}
            onChange={(e) => setCaption(e.target.value)}
            placeholder="Caption for next upload (optional)"
            className="input-field"
          />
          <input
            ref={fileInputRef}
            type="file"
            accept="image/*,video/*"
            className="hidden"
            onChange={handleUpload}
          />
          <div className="grid grid-cols-2 gap-3">
            <button
              type="button"
              disabled={uploading || !album}
              onClick={() => openPicker('image/*', 'user')}
              className="btn-primary flex items-center justify-center gap-2 px-3 py-3 text-sm"
            >
              <Camera className="h-4 w-4" />
              Take photo
            </button>
            <button
              type="button"
              disabled={uploading || !album}
              onClick={() => openPicker('image/*')}
              className="btn-secondary flex items-center justify-center gap-2 px-3 py-3 text-sm"
            >
              <ImageIcon className="h-4 w-4" />
              Photo library
            </button>
            <button
              type="button"
              disabled={uploading || !album}
              onClick={() => openPicker('video/*', 'user')}
              className="btn-primary flex items-center justify-center gap-2 px-3 py-3 text-sm"
            >
              <Video className="h-4 w-4" />
              Record video
            </button>
            <button
              type="button"
              disabled={uploading || !album}
              onClick={() => openPicker('video/*')}
              className="btn-secondary flex items-center justify-center gap-2 px-3 py-3 text-sm"
            >
              <Video className="h-4 w-4" />
              Video library
            </button>
          </div>
          {uploading && <p className="text-sm text-navy/60">Uploading...</p>}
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
            <p className="text-navy/60">This album is empty. Upload your first photo or video.</p>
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
                    <img src={item.thumbnailUrl || item.url} alt="" className="h-full w-full object-cover" />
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
