/** Firestore commits at most 500 writes at once. */
const BATCH_SIZE = 400;

/**
 * Removes everything stored about someone whose sign-in was deleted.
 *
 * Safe to run again after a failure: each step looks for what is still there,
 * and the profile goes last.
 *
 * @param db Firestore
 * @param bucket the Storage bucket
 */
export async function eraseAccount({ db, bucket, uid }) {
  const find = async (collection, field, op, value) =>
    (await db.collection(collection).where(field, op, value).get()).docs;

  await leaveFamilies({ db, bucket, uid, find });

  const [moments, media, albums, news, chats, made, received, bells, links, asks, tokens, numbers, reports] =
    await Promise.all([
      find('moments', 'senderUid', '==', uid),
      find('media', 'uploaderUid', '==', uid),
      find('albums', 'createdByUid', '==', uid),
      find('announcements', 'authorUid', '==', uid),
      find('conversations', 'participantUids', 'array-contains', uid),
      find('callSessions', 'callerUid', '==', uid),
      find('callSessions', 'receiverUids', 'array-contains', uid),
      find('doorbellEvents', 'ringerUid', '==', uid),
      find('connectRequests', 'requestedByUid', '==', uid),
      find('minorJoinRequests', 'userUid', '==', uid),
      find('voipTokens', 'uid', '==', uid),
      find('phoneDirectory', 'uid', '==', uid),
      find('reports', 'reporterUid', '==', uid),
    ]);

  await deleteFiles(
    bucket,
    [...moments, ...media, ...news].flatMap((d) => filesOf(d.data()))
  );
  await Promise.all([
    bucket.deleteFiles({ prefix: `users/${uid}/` }),
    ...chats.map((chat) => bucket.deleteFiles({ prefix: `chats/${chat.id}/` })),
  ]);

  await tidyAlbums({ db, media, uid });
  // These hold their messages and answers in collections underneath.
  for (const doc of [...chats, ...news]) await db.recursiveDelete(doc.ref);
  await write(
    db,
    [...moments, ...media, ...made, ...received, ...bells, ...asks, ...tokens, ...numbers],
    (batch, doc) => batch.delete(doc.ref)
  );

  // Other people still use these, so only the name goes.
  await write(db, albums, (batch, doc) =>
    batch.update(doc.ref, { createdByUid: '', createdByName: 'Former member' })
  );
  await write(db, links, (batch, doc) =>
    batch.update(doc.ref, { requestedByUid: '', requestedByName: 'Former member' })
  );
  // Reports stay so that a dangerous person cannot be un-reported.
  await write(db, reports, (batch, doc) => batch.update(doc.ref, { reporterUid: '' }));

  await db.collection('users').doc(uid).delete();
}

async function leaveFamilies({ db, bucket, uid, find }) {
  const families = await find('familyGroups', 'memberUids', 'array-contains', uid);
  const run = await find('familyGroups', 'adminUid', '==', uid);
  const all = new Map([...families, ...run].map((d) => [d.id, d]));

  for (const family of all.values()) {
    // An answer to an invitation has no other link to the person.
    const news = await find('announcements', 'groupId', '==', family.id);
    await write(db, news, (batch, doc) => batch.delete(doc.ref.collection('rsvps').doc(uid)));

    if (family.data().adminUid !== uid) {
      await removeFromRoster(db, family.ref, uid);
      continue;
    }
    const heir = (await find('familyMembers', 'groupId', '==', family.id))
      .filter((m) => m.data().uid !== uid && family.data().memberUids?.includes(m.data().uid))
      .sort((a, b) => (a.data().joinedAt ?? 0) - (b.data().joinedAt ?? 0))[0];
    if (!heir) {
      await eraseFamily({ db, bucket, family, find });
      continue;
    }
    const batch = db.batch();
    batch.update(heir.ref, { role: 'admin', relationship: 'admin', relationshipPending: false });
    batch.update(family.ref, { adminUid: heir.data().uid });
    await batch.commit();
    await removeFromRoster(db, family.ref, uid);
  }

  const memberships = await find('familyMembers', 'uid', '==', uid);
  await write(db, memberships, (batch, doc) => batch.delete(doc.ref));
}

/** Read and written together, so someone joining meanwhile is not lost. */
const removeFromRoster = (db, ref, uid) =>
  db.runTransaction(async (tx) => {
    const memberUids = (await tx.get(ref)).data()?.memberUids;
    if (memberUids?.includes(uid)) {
      tx.update(ref, { memberUids: memberUids.filter((other) => other !== uid) });
    }
  });

/** Nobody belongs to this family any more. */
async function eraseFamily({ db, bucket, family, find }) {
  const [codes, members, linked, ...contents] = await Promise.all([
    find('inviteCodeIndex', 'groupId', '==', family.id),
    find('familyMembers', 'groupId', '==', family.id),
    find('familyGroups', 'connectedGroupIds', 'array-contains', family.id),
    ...['moments', 'media', 'albums', 'doorbellEvents', 'minorJoinRequests'].map((name) =>
      find(name, 'groupId', '==', family.id)
    ),
    find('connectRequests', 'fromGroupId', '==', family.id),
    find('connectRequests', 'toGroupId', '==', family.id),
  ]);
  const news = await find('announcements', 'groupId', '==', family.id);

  await Promise.all(
    ['moments', 'gallery', 'announcements'].map((folder) =>
      bucket.deleteFiles({ prefix: `${folder}/${family.id}/` })
    )
  );
  for (const doc of news) await db.recursiveDelete(doc.ref);
  await write(db, linked, (batch, doc) =>
    batch.update(doc.ref, {
      connectedGroupIds: doc.data().connectedGroupIds.filter((id) => id !== family.id),
    })
  );
  await write(db, [...codes, ...members, ...contents.flat()], (batch, doc) =>
    batch.delete(doc.ref)
  );
  await family.ref.delete();
}

/** Albums other people still use must not show a deleted cover or count. */
async function tidyAlbums({ db, media, uid }) {
  const albumIds = new Set(media.map((d) => d.data().albumId).filter(Boolean));
  for (const id of albumIds) {
    const ref = db.collection('albums').doc(id);
    if (!(await ref.get()).exists) continue;
    const left = (await db.collection('media').where('albumId', '==', id).get()).docs
      .map((d) => d.data())
      .filter((item) => item.uploaderUid !== uid);
    await ref.update({
      mediaCount: left.length,
      coverUrl: left.find((item) => item.type === 'photo')?.url ?? '',
    });
  }
}

/**
 * Where a document's files are in Storage. The addresses were written by
 * members, so only files in the document's own family are returned.
 */
export function filesOf(data) {
  const urls = [
    data.url,
    data.thumbnailUrl,
    ...(data.media ?? []).flatMap((m) => [m.url, m.thumbnailUrl]),
  ];
  return urls.flatMap((url) => {
    const encoded = /\/o\/([^?#]+)/.exec(url ?? '')?.[1];
    if (!encoded) return [];
    let path;
    try {
      path = decodeURIComponent(encoded);
    } catch {
      return [];
    }
    const ours = ['moments', 'gallery', 'announcements'].some((folder) =>
      path.startsWith(`${folder}/${data.groupId}/`)
    );
    return ours ? [path] : [];
  });
}

async function deleteFiles(bucket, paths) {
  await Promise.all(
    [...new Set(paths)].map((path) => bucket.file(path).delete({ ignoreNotFound: true }))
  );
}

async function write(db, docs, change) {
  const unique = [...new Map(docs.map((d) => [d.ref.path, d])).values()];
  for (let i = 0; i < unique.length; i += BATCH_SIZE) {
    const batch = db.batch();
    unique.slice(i, i + BATCH_SIZE).forEach((doc) => change(batch, doc));
    await batch.commit();
  }
}
