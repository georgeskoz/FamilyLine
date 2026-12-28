'use client';

import { useState, useEffect } from 'react';
import Link from 'next/link';
import { Images, Plus, FolderOpen } from 'lucide-react';
import { collection, addDoc } from 'firebase/firestore';
import { getDb, useFamilyGroups, useAlbums } from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { refuseOffensiveText } from '@/lib/contentFilter';
import { friendlyError } from '@/lib/friendlyError';
import { useAuthContext } from '@/components/AuthProvider';

export default function GalleryPage() {
  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const { groups } = useFamilyGroups(firebaseUser?.uid, authReady);
  const [activeGroupId, setActiveGroupId] = useState('');
  const { albums, loading, error } = useAlbums(activeGroupId || undefined);
  const [showCreate, setShowCreate] = useState(false);
  const [albumName, setAlbumName] = useState('');
  const [creating, setCreating] = useState(false);
  const [createError, setCreateError] = useState('');

  useEffect(() => {
    if (groups.length > 0 && !activeGroupId) {
      setActiveGroupId(groups[0].id);
    }
  }, [groups, activeGroupId]);

  const handleCreateAlbum = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!firebaseUser || !activeGroupId || !albumName.trim()) return;
    const trimmed = albumName.trim();
    setCreateError('');
    const taken = albums.some((album) => album.name.trim().toLowerCase() === trimmed.toLowerCase());
    if (taken) {
      setCreateError(`You already have an album called “${trimmed}”. Please pick another name.`);
      return;
    }

    setCreating(true);
    try {
      refuseOffensiveText(trimmed);
      await addDoc(collection(getDb(), 'albums'), {
        groupId: activeGroupId,
        name: trimmed,
        description: '',
        coverUrl: '',
        createdByUid: firebaseUser.uid,
        createdByName: userProfile?.displayName ?? 'You',
        createdAt: Date.now(),
        mediaCount: 0,
      });
      setAlbumName('');
      setShowCreate(false);
    } catch (err) {
      console.error('[gallery] could not create album:', err);
      setCreateError(friendlyError(err, 'We couldn’t make that album. Please try again.'));
    } finally {
      setCreating(false);
    }
  };

  return (
    <AuthGuard>
      <AppShell title="Photo albums">
        {groups.length > 1 && (
          <select
            value={activeGroupId}
            onChange={(e) => setActiveGroupId(e.target.value)}
            className="input-field mb-6"
          >
            {groups.map((g) => (
              <option key={g.id} value={g.id}>
                {g.name}
              </option>
            ))}
          </select>
        )}

        <div className="mb-6 flex items-center justify-between gap-3">
          <p className="text-sm text-navy/60">Photos and videos your family shares.</p>
          <button
            type="button"
            onClick={() => setShowCreate(true)}
            className="btn-primary flex shrink-0 items-center gap-2 px-4 py-2 text-sm"
            disabled={!activeGroupId}
          >
            <Plus className="h-4 w-4" />
            New album
          </button>
        </div>

        {showCreate && (
          <form onSubmit={handleCreateAlbum} className="card mb-6 space-y-4">
            <h2 className="text-lg font-semibold text-navy">Name your album</h2>
            <input
              type="text"
              value={albumName}
              onChange={(e) => setAlbumName(e.target.value)}
              placeholder="For example, Summer 2026"
              aria-label="Album name"
              className="input-field"
              required
              autoFocus
            />
            {createError && (
              <p className="text-sm text-red-700" role="alert">
                {createError}
              </p>
            )}
            <div className="flex gap-3">
              <button type="submit" className="btn-primary flex-1" disabled={creating}>
                {creating ? 'Creating…' : 'Create'}
              </button>
              <button
                type="button"
                className="btn-secondary flex-1"
                onClick={() => {
                  setShowCreate(false);
                  setAlbumName('');
                  setCreateError('');
                }}
              >
                Cancel
              </button>
            </div>
          </form>
        )}

        {loading ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
          </div>
        ) : error ? (
          <div className="card py-8 text-center text-navy/70">
            We couldn’t load your albums. Please try again in a moment.
          </div>
        ) : albums.length === 0 ? (
          <div className="card py-10 text-center">
            <Images className="mx-auto mb-3 h-12 w-12 text-navy/20" />
            <p className="mb-4 text-navy/60">
              No albums yet. Make one and share your first photos.
            </p>
            <button type="button" onClick={() => setShowCreate(true)} className="btn-primary">
              Make an album
            </button>
          </div>
        ) : (
          <div className="grid grid-cols-2 gap-4">
            {albums.map((album) => (
              <Link
                key={album.id}
                href={`/gallery/${album.id}`}
                className="card overflow-hidden p-0 transition-shadow hover:shadow-md"
              >
                <div className="flex aspect-square items-center justify-center bg-warm-cream">
                  {album.coverUrl ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={album.coverUrl} alt="" className="h-full w-full object-cover" />
                  ) : (
                    <FolderOpen className="h-12 w-12 text-navy/20" />
                  )}
                </div>
                <div className="p-4">
                  <p className="truncate font-semibold text-navy">{album.name}</p>
                  <p className="text-sm text-navy/50">
                    {album.mediaCount ?? 0}{' '}
                    {album.mediaCount === 1 ? 'photo or video' : 'photos and videos'}
                  </p>
                </div>
              </Link>
            ))}
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}
