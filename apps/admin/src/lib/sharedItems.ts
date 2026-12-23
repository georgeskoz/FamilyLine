import { Media, Moment } from '@familyline/shared';

interface SharedItemFields {
  id: string;
  groupId: string;
  kind: 'photo' | 'video' | 'voice';
  url: string;
  personName: string;
  caption: string;
  createdAt: number;
  flagged: boolean;
}

/** A moment or an album photo, in the one shape the content pages show. */
export type SharedItem = SharedItemFields &
  ({ source: 'moments'; original: Moment } | { source: 'media'; original: Media });

export const KIND_LABELS: Record<SharedItem['kind'], string> = {
  photo: 'Photo',
  video: 'Video',
  voice: 'Voice note',
};

export const fromMoment = (m: Moment): SharedItem => ({
  source: 'moments',
  original: m,
  id: m.id,
  groupId: m.groupId,
  kind: m.type,
  url: m.url,
  personName: m.senderName,
  caption: '',
  createdAt: m.createdAt,
  flagged: Boolean(m.flagged),
});

export const fromMedia = (m: Media): SharedItem => ({
  source: 'media',
  original: m,
  id: m.id,
  groupId: m.groupId,
  kind: m.type,
  url: m.url,
  personName: m.uploaderName ?? 'Unknown',
  caption: m.caption,
  createdAt: m.uploadedAt,
  flagged: m.flagged,
});
