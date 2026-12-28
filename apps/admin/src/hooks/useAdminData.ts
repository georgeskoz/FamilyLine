'use client';

import { collection, query, where } from 'firebase/firestore';
import { getDb } from '@familyline/shared';
import { useCollection } from './useCollection';
import {
  normalizeConnectRequest,
  normalizeFamilyMember,
  normalizeGroup,
  normalizeMedia,
  normalizeMinorRequest,
  normalizeMoment,
  normalizeReport,
  normalizeUser,
} from '@/lib/normalize';

const all = (name: string) => () => query(collection(getDb(), name));
const matching = (name: string, field: string, value: unknown) => () =>
  query(collection(getDb(), name), where(field, '==', value));

export const usePeople = () => useCollection(all('users'), normalizeUser);
export const useFamilies = () => useCollection(all('familyGroups'), normalizeGroup);
export const useMemberships = () => useCollection(all('familyMembers'), normalizeFamilyMember);
export const useConnectRequests = () =>
  useCollection(all('connectRequests'), normalizeConnectRequest);
export const useChildRequests = () =>
  useCollection(all('minorJoinRequests'), normalizeMinorRequest);
export const useMoments = () => useCollection(all('moments'), normalizeMoment);
export const useAlbumMedia = () => useCollection(all('media'), normalizeMedia);
export const useFlaggedMoments = () =>
  useCollection(matching('moments', 'flagged', true), normalizeMoment);
export const useFlaggedMedia = () =>
  useCollection(matching('media', 'flagged', true), normalizeMedia);

export const useOpenReports = () =>
  useCollection(matching('reports', 'status', 'open'), normalizeReport);

/** What is waiting for the admin: shown in the menu and on the dashboard. */
export function useWaiting() {
  const children = useCollection(
    matching('minorJoinRequests', 'status', 'pending'),
    normalizeMinorRequest
  );
  const connections = useCollection(
    matching('connectRequests', 'status', 'pending'),
    normalizeConnectRequest
  );
  const moments = useFlaggedMoments();
  const media = useFlaggedMedia();
  const reports = useOpenReports();
  return {
    // Reports are left out: they need the newest security rules, and the rest of
    // the panel should work without them.
    sources: [children, connections, moments, media],
    children: children.data?.length ?? 0,
    connections: connections.data?.length ?? 0,
    reports: reports.data?.length ?? 0,
    flagged: (moments.data?.length ?? 0) + (media.data?.length ?? 0),
  };
}
