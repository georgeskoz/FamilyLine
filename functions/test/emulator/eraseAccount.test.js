import assert from 'node:assert/strict';
import { before, test } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { eraseAccount } from '../../eraseAccount.js';

initializeApp({ projectId: 'demo-familyline', storageBucket: 'demo-familyline.appspot.com' });
const db = getFirestore();
const bucket = getStorage().bucket();
const url = (path) =>
  `https://firebasestorage.googleapis.com/v0/b/x/o/${encodeURIComponent(path)}?alt=media`;

/** Ann runs A (with bob, cy) and Solo (alone). She is a member of bob's B. */
const docs = {
  'users/ann': { displayName: 'Ann' },
  'users/bob': { displayName: 'Bob' },
  'familyGroups/A': { adminUid: 'ann', memberUids: ['ann', 'bob', 'cy'] },
  'familyGroups/Solo': { adminUid: 'ann', memberUids: ['ann'] },
  'familyGroups/B': {
    adminUid: 'bob',
    memberUids: ['bob', 'ann'],
    connectedGroupIds: ['Solo', 'Z'],
  },
  'familyMembers/ann__A': { uid: 'ann', groupId: 'A', joinedAt: 1, role: 'admin' },
  'familyMembers/bob__A': { uid: 'bob', groupId: 'A', joinedAt: 3, role: 'member' },
  'familyMembers/cy__A': { uid: 'cy', groupId: 'A', joinedAt: 2, role: 'member' },
  'familyMembers/ann__Solo': { uid: 'ann', groupId: 'Solo', joinedAt: 1, role: 'admin' },
  'familyMembers/ann__B': { uid: 'ann', groupId: 'B', joinedAt: 5, role: 'member' },
  'inviteCodeIndex/SOLO22': { groupId: 'Solo' },
  'moments/hers': { groupId: 'A', senderUid: 'ann', url: url('moments/A/ann/1.jpg') },
  'moments/his': { groupId: 'A', senderUid: 'bob', url: url('moments/A/bob/1.jpg') },
  // Someone could write any address here; only the family's own files may go.
  'moments/trick': { groupId: 'A', senderUid: 'ann', url: url('moments/B/bob/1.jpg') },
  'albums/al': {
    groupId: 'A',
    createdByUid: 'ann',
    createdByName: 'Ann',
    mediaCount: 2,
    coverUrl: 'x',
  },
  'media/p1': {
    albumId: 'al',
    groupId: 'A',
    uploaderUid: 'ann',
    type: 'photo',
    url: url('gallery/A/al/1.jpg'),
  },
  'media/p2': { albumId: 'al', groupId: 'A', uploaderUid: 'bob', type: 'photo', url: 'bobs' },
  'announcements/n1': { groupId: 'A', authorUid: 'ann', title: 'Hi' },
  'announcements/n1/rsvps/bob': { uid: 'bob' },
  'announcements/n2': { groupId: 'A', authorUid: 'bob', title: 'Party' },
  'announcements/n2/rsvps/ann': { uid: 'ann' },
  'announcements/n2/rsvps/bob': { uid: 'bob' },
  'conversations/ann__bob': { participantUids: ['ann', 'bob'] },
  'conversations/ann__bob/messages/m': { senderUid: 'ann', text: 'hi' },
  'conversations/bob__cy': { participantUids: ['bob', 'cy'] },
  'callSessions/c1': { callerUid: 'bob', receiverUids: ['ann'] },
  'callSessions/c2': { callerUid: 'bob', receiverUids: ['cy'] },
  'voipTokens/t': { uid: 'ann' },
  'phoneDirectory/+15145550142': { uid: 'ann', displayName: 'Ann' },
  'reports/r1': { reporterUid: 'ann', reportedUid: 'cy' },
  'reports/r2': { reporterUid: 'cy', reportedUid: 'ann' },
};
const files = [
  'users/ann/a.jpg',
  'moments/A/ann/1.jpg',
  'moments/A/bob/1.jpg',
  'moments/B/bob/1.jpg',
  'gallery/A/al/1.jpg',
  'chats/ann__bob/media/1.jpg',
  'chats/bob__cy/media/1.jpg',
  'moments/Solo/ann/1.jpg',
];

const read = async (path) => (await db.doc(path).get()).data();

before(async () => {
  await Promise.all([
    ...Object.entries(docs).map(([path, data]) => db.doc(path).set(data)),
    ...files.map((path) => bucket.file(path).save('x')),
  ]);
  await eraseAccount({ db, bucket, uid: 'ann' });
});

test('her things are gone and everyone else’s stay', async () => {
  const gone = [
    'users/ann',
    'familyMembers/ann__A',
    'familyMembers/ann__B',
    'moments/hers',
    'media/p1',
    'announcements/n1',
    'announcements/n1/rsvps/bob',
    'announcements/n2/rsvps/ann',
    'conversations/ann__bob',
    'conversations/ann__bob/messages/m',
    'callSessions/c1',
    'voipTokens/t',
    'phoneDirectory/+15145550142',
  ];
  for (const path of gone) assert.equal(await read(path), undefined, path);
  const kept = [
    'users/bob',
    'moments/his',
    'media/p2',
    'announcements/n2',
    'announcements/n2/rsvps/bob',
    'conversations/bob__cy',
    'callSessions/c2',
  ];
  for (const path of kept) assert.ok(await read(path), path);
});

test('the longest-standing relative takes over her family', async () => {
  const family = await read('familyGroups/A');
  assert.equal(family.adminUid, 'cy');
  assert.deepEqual(family.memberUids, ['bob', 'cy']);
  assert.equal((await read('familyMembers/cy__A')).role, 'admin');
  assert.deepEqual((await read('familyGroups/B')).memberUids, ['bob']);
});

test('a family with nobody left is deleted', async () => {
  assert.equal(await read('familyGroups/Solo'), undefined);
  assert.equal(await read('inviteCodeIndex/SOLO22'), undefined);
  assert.deepEqual((await read('familyGroups/B')).connectedGroupIds, ['Z']);
});

test('shared albums and reports stay without her name', async () => {
  const album = await read('albums/al');
  assert.equal(album.createdByName, 'Former member');
  assert.equal(album.mediaCount, 1);
  assert.equal(album.coverUrl, 'bobs');
  assert.equal((await read('reports/r1')).reporterUid, '');
  assert.equal((await read('reports/r2')).reportedUid, 'ann');
});

test('only her files are deleted', async () => {
  const [left] = await bucket.getFiles();
  assert.deepEqual(left.map((f) => f.name).sort(), [
    'chats/bob__cy/media/1.jpg',
    'moments/A/bob/1.jpg',
    'moments/B/bob/1.jpg',
  ]);
});

test('running again after it finished does nothing', async () => {
  await eraseAccount({ db, bucket, uid: 'ann' });
  assert.equal((await read('familyGroups/A')).adminUid, 'cy');
});
