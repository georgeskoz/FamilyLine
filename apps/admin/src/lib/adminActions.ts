import {
  arrayRemove,
  collection,
  deleteField,
  doc,
  DocumentReference,
  getDoc,
  getDocs,
  increment,
  query,
  where,
  writeBatch,
} from 'firebase/firestore';
import { deleteObject, ref } from 'firebase/storage';
import { FamilyGroup, getDb, getStorageInstance, Media, Moment, Report } from '@familyline/shared';
import { peopleToUnlink } from './families';
import {
  normalizeFamilyMember,
  normalizeGroup,
  normalizeMedia,
  normalizeMoment,
} from './normalize';

const find = async (name: string, field: string, value: unknown) =>
  (await getDocs(query(collection(getDb(), name), where(field, '==', value)))).docs;

async function loadFamiliesAndMemberships() {
  const [families, memberships] = await Promise.all([
    getDocs(collection(getDb(), 'familyGroups')),
    getDocs(collection(getDb(), 'familyMembers')),
  ]);
  return {
    families: families.docs.map((d) => normalizeGroup(d.id, d.data())),
    memberships: memberships.docs.map((d) => normalizeFamilyMember(d.id, d.data())),
  };
}

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------

/**
 * Blocks the account and takes the person out of every family. The profile is
 * kept, because the website creates a fresh one for anybody who signs in
 * without one. `newAdmins` maps each family they run to who takes over; a
 * family with nobody to take over is archived.
 */
export async function removePerson(uid: string, newAdmins: Record<string, string>) {
  const db = getDb();
  const [groups, memberships, childRequests] = await Promise.all([
    getDocs(query(collection(db, 'familyGroups'), where('memberUids', 'array-contains', uid))),
    find('familyMembers', 'uid', uid),
    find('minorJoinRequests', 'userUid', uid),
  ]);

  const batch = writeBatch(db);
  const archived = new Set<string>();
  const runs = await find('familyGroups', 'adminUid', uid);
  for (const group of runs) {
    const newAdmin = newAdmins[group.id];
    if (!newAdmin) {
      archived.add(group.id);
      batch.update(group.ref, { archived: true });
      continue;
    }
    const [membership] = (await find('familyMembers', 'uid', newAdmin)).filter(
      (d) => d.data().groupId === group.id
    );
    if (!membership) throw new Error('The new family admin is no longer in that family.');
    batch.update(group.ref, { adminUid: newAdmin });
    batch.update(membership.ref, {
      role: 'admin',
      relationship: 'admin',
      relationshipPending: false,
    });
  }
  groups.docs
    .filter((d) => !archived.has(d.id))
    .forEach((d) => batch.update(d.ref, { memberUids: arrayRemove(uid) }));
  memberships
    .filter((d) => !archived.has(String(d.data().groupId)))
    .forEach((d) => batch.delete(d.ref));
  childRequests
    .filter((d) => d.data().status === 'pending')
    .forEach((d) => batch.update(d.ref, { status: 'rejected', reviewedAt: Date.now() }));
  batch.update(doc(db, 'users', uid), {
    status: 'suspended',
    suspended: true,
    removedAt: Date.now(),
  });
  await batch.commit();
}

export async function setPersonPaused(uid: string, paused: boolean) {
  const batch = writeBatch(getDb());
  batch.update(doc(getDb(), 'users', uid), {
    status: paused ? 'suspended' : 'active',
    suspended: paused,
    ...(paused ? {} : { removedAt: deleteField() }),
  });
  await batch.commit();
}

// ---------------------------------------------------------------------------
// Linked families
// ---------------------------------------------------------------------------

export async function unlinkFamilies(aId: string, bId: string) {
  const db = getDb();
  const { families, memberships } = await loadFamiliesAndMemberships();
  const a = families.find((f) => f.id === aId);
  const b = families.find((f) => f.id === bId);

  const batch = writeBatch(db);
  const unlink = (group: FamilyGroup, otherId: string, other?: FamilyGroup) => {
    const leaving = other ? peopleToUnlink(group, other, families, memberships) : [];
    batch.update(doc(db, 'familyGroups', group.id), {
      connectedGroupIds: arrayRemove(otherId),
      ...(leaving.length > 0 ? { memberUids: arrayRemove(...leaving) } : {}),
    });
  };
  if (a) unlink(a, bId, b);
  if (b) unlink(b, aId, a);

  // Either family may have asked first, so close both possible requests.
  for (const id of [`${aId}_${bId}`, `${bId}_${aId}`]) {
    const request = await getDoc(doc(db, 'connectRequests', id));
    if (request.data()?.status === 'accepted') {
      batch.update(request.ref, { status: 'rejected', disconnectedAt: Date.now() });
    }
  }
  await batch.commit();
}

// ---------------------------------------------------------------------------
// Photos, videos and voice messages
// ---------------------------------------------------------------------------

/**
 * Deletes a stored file. The address was written by a member, so only files in
 * that family's own folder are touched. A file already gone counts as deleted.
 */
async function deleteFamilyFile(url: string, groupId: string) {
  if (!url || !groupId) return;
  let file;
  try {
    file = ref(getStorageInstance(), url);
  } catch {
    return; // Not one of our files.
  }
  const inFamilyFolder = ['moments', 'gallery', 'announcements'].some((folder) =>
    file.fullPath.startsWith(`${folder}/${groupId}/`)
  );
  if (!inFamilyFolder) return;
  try {
    await deleteObject(file);
  } catch (err) {
    const code = (err as { code?: string } | null)?.code;
    if (code !== 'storage/object-not-found' && code !== 'storage/bucket-not-found') throw err;
  }
}

const deleteFamilyFiles = (urls: (string | undefined)[], groupId: string) =>
  Promise.all(Array.from(new Set(urls)).map((url) => deleteFamilyFile(url ?? '', groupId)));

export async function deleteMoment(moment: Moment) {
  await deleteFamilyFiles([moment.url, moment.thumbnailUrl], moment.groupId);
  const batch = writeBatch(getDb());
  batch.delete(doc(getDb(), 'moments', moment.id));
  await batch.commit();
}

export async function deleteAlbumItem(item: Media) {
  await deleteFamilyFiles([item.url, item.thumbnailUrl], item.groupId);
  const batch = writeBatch(getDb());
  batch.delete(doc(getDb(), 'media', item.id));
  const album = await getDoc(doc(getDb(), 'albums', item.albumId));
  if (album.exists()) {
    const cover = album.data().coverUrl;
    batch.update(album.ref, {
      ...(Number(album.data().mediaCount ?? 0) > 0 ? { mediaCount: increment(-1) } : {}),
      ...(cover && (cover === item.url || cover === item.thumbnailUrl) ? { coverUrl: '' } : {}),
    });
  }
  await batch.commit();
}

// ---------------------------------------------------------------------------
// Deleting a family
// ---------------------------------------------------------------------------

/** What deleting a family would destroy, for the confirmation. */
export async function countFamilyContent(groupId: string) {
  const [moments, media, news] = await Promise.all(
    ['moments', 'media', 'announcements'].map((name) => find(name, 'groupId', groupId))
  );
  return { moments: moments.length, media: media.length, news: news.length };
}

/**
 * Deletes a family and everything it shared. Accounts, private chats and call
 * history belong to the people, so they stay. The family itself goes last, so
 * that a failure part-way can be fixed by deleting it again.
 */
export async function deleteFamily(group: FamilyGroup) {
  const db = getDb();
  const { families, memberships } = await loadFamiliesAndMemberships();
  const [moments, albums, media, allNews, doorbells, childRequests, sent, received, codes] =
    await Promise.all([
      find('moments', 'groupId', group.id),
      find('albums', 'groupId', group.id),
      find('media', 'groupId', group.id),
      getDocs(collection(db, 'announcements')).then((snap) => snap.docs),
      find('doorbellEvents', 'groupId', group.id),
      find('minorJoinRequests', 'groupId', group.id),
      find('connectRequests', 'fromGroupId', group.id),
      find('connectRequests', 'toGroupId', group.id),
      find('inviteCodeIndex', 'groupId', group.id),
    ]);

  // News shared with other families points at the same photos.
  const newsUrls = (docs: typeof allNews) =>
    docs.flatMap((d) => ((d.data().media ?? []) as { url?: string }[]).map((m) => m.url ?? ''));
  const news = allNews.filter((d) => d.data().groupId === group.id);
  const stillUsed = new Set(newsUrls(allNews.filter((d) => d.data().groupId !== group.id)));
  const replies = (
    await Promise.all(news.map((d) => getDocs(collection(db, 'announcements', d.id, 'rsvps'))))
  ).flatMap((snap) => snap.docs);

  await deleteFamilyFiles(
    [
      ...[...moments, ...media].flatMap((d) => [d.data().url, d.data().thumbnailUrl]),
      ...newsUrls(news).filter((url) => !stillUsed.has(url)),
    ],
    group.id
  );

  const contents: DocumentReference[] = [
    ...replies,
    ...news,
    ...moments,
    ...media,
    ...albums,
    ...doorbells,
    ...childRequests,
    ...sent,
    ...received,
  ].map((d) => d.ref);
  for (let i = 0; i < contents.length; i += 400) {
    const batch = writeBatch(db);
    contents.slice(i, i + 400).forEach((r) => batch.delete(r));
    await batch.commit();
  }

  const batch = writeBatch(db);
  families
    .filter((f) => f.connectedGroupIds?.includes(group.id))
    .forEach((linked) => {
      const leaving = peopleToUnlink(linked, group, families, memberships);
      batch.update(doc(db, 'familyGroups', linked.id), {
        connectedGroupIds: arrayRemove(group.id),
        ...(leaving.length > 0 ? { memberUids: arrayRemove(...leaving) } : {}),
      });
    });
  memberships
    .filter((m) => m.groupId === group.id)
    .forEach((m) => batch.delete(doc(db, 'familyMembers', m.id)));
  codes.forEach((d) => batch.delete(d.ref));
  batch.delete(doc(db, 'familyGroups', group.id));
  await batch.commit();
}

// ---------------------------------------------------------------------------
// Reports from members
// ---------------------------------------------------------------------------

export async function settleReport(id: string) {
  const batch = writeBatch(getDb());
  batch.update(doc(getDb(), 'reports', id), { status: 'handled', handledAt: Date.now() });
  await batch.commit();
}

/** Deletes what was reported, if it is still there, and settles the report. */
export async function deleteReportedContent(report: Report) {
  const db = getDb();
  const collectionName = { moment: 'moments', media: 'media', announcement: 'announcements' }[
    report.targetType as 'moment' | 'media' | 'announcement'
  ];
  if (!collectionName) throw new Error('This cannot be deleted from here.');
  const found = await getDoc(doc(db, collectionName, report.targetId));
  if (found.exists()) {
    if (report.targetType === 'moment') {
      await deleteMoment(normalizeMoment(found.id, found.data()));
    } else if (report.targetType === 'media') {
      await deleteAlbumItem(normalizeMedia(found.id, found.data()));
    } else {
      const replies = await getDocs(collection(found.ref, 'rsvps'));
      await deleteFamilyFiles(
        ((found.data().media ?? []) as { url?: string }[]).map((m) => m.url),
        String(found.data().groupId ?? '')
      );
      const batch = writeBatch(db);
      replies.docs.forEach((d) => batch.delete(d.ref));
      batch.delete(found.ref);
      await batch.commit();
    }
  }
  await settleReport(report.id);
}
