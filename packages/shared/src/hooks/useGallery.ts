'use client';

import { useEffect, useState } from 'react';
import { collection, query, where, orderBy, onSnapshot } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import { Album, Media } from '../types';

function mapAlbum(id: string, data: Record<string, unknown>): Album {
  return {
    id,
    groupId: String(data.groupId ?? ''),
    name: String(data.name ?? 'Untitled'),
    description: String(data.description ?? ''),
    coverUrl: String(data.coverUrl ?? ''),
    createdByUid: String(data.createdByUid ?? ''),
    createdByName: String(data.createdByName ?? ''),
    createdAt: Number(data.createdAt ?? 0),
    mediaCount: Number(data.mediaCount ?? 0),
  };
}

function mapMedia(id: string, data: Record<string, unknown>): Media {
  return {
    id,
    albumId: String(data.albumId ?? ''),
    groupId: String(data.groupId ?? ''),
    uploaderUid: String(data.uploaderUid ?? ''),
    uploaderName: String(data.uploaderName ?? ''),
    type: (data.type as Media['type']) ?? 'photo',
    url: String(data.url ?? ''),
    thumbnailUrl: String(data.thumbnailUrl ?? data.url ?? ''),
    caption: String(data.caption ?? ''),
    uploadedAt: Number(data.uploadedAt ?? 0),
    flagged: Boolean(data.flagged),
    flagReason: String(data.flagReason ?? ''),
    moderationStatus: data.moderationStatus as Media['moderationStatus'],
  };
}

export function useAlbums(groupId: string | undefined) {
  const [albums, setAlbums] = useState<Album[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!groupId) {
      setAlbums([]);
      setLoading(false);
      return;
    }

    setLoading(true);
    const q = query(
      collection(getDb(), 'albums'),
      where('groupId', '==', groupId),
      orderBy('createdAt', 'desc')
    );

    const unsubscribe = onSnapshot(
      q,
      (snap) => {
        setAlbums(snap.docs.map((d) => mapAlbum(d.id, d.data() as Record<string, unknown>)));
        setLoading(false);
        setError(null);
      },
      (err) => {
        console.error('[gallery] listener failed:', err);
        setError('We couldn’t load these photos. Please try again in a moment.');
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [groupId]);

  return { albums, loading, error };
}

export function useAlbumMedia(albumId: string | undefined) {
  const [media, setMedia] = useState<Media[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!albumId) {
      setMedia([]);
      setLoading(false);
      return;
    }

    setLoading(true);
    const q = query(
      collection(getDb(), 'media'),
      where('albumId', '==', albumId),
      orderBy('uploadedAt', 'desc')
    );

    const unsubscribe = onSnapshot(
      q,
      (snap) => {
        setMedia(snap.docs.map((d) => mapMedia(d.id, d.data() as Record<string, unknown>)));
        setLoading(false);
        setError(null);
      },
      (err) => {
        console.error('[gallery] listener failed:', err);
        setError('We couldn’t load these photos. Please try again in a moment.');
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [albumId]);

  return { media, loading, error };
}
