import assert from 'node:assert/strict';
import { after, before, beforeEach, describe, test } from 'node:test';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  addDoc,
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  increment,
  limit,
  orderBy,
  query,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import { get, ref as dbRef, remove, set } from 'firebase/database';
import { deleteObject, getBytes, ref as fileRef, uploadBytes } from 'firebase/storage';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const rules = (name) => readFileSync(root + name, 'utf8');
const NOW = 1_760_000_000_000;

/** Families: A = ann (admin), bob, connie (roster only, via a connection). B = cat. */
let env;
const as = (uid) => (uid ? env.authenticatedContext(uid) : env.unauthenticatedContext());
const db = (uid) => as(uid).firestore();
const at = (uid, path) => doc(db(uid), path);

const yearsAgo = (years) => {
  const d = new Date();
  return `${d.getUTCFullYear() - years}-01-01`;
};

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-familyline',
    firestore: { rules: rules('firestore.rules'), host: '127.0.0.1', port: 8080 },
    database: { rules: rules('database.rules.json'), host: '127.0.0.1', port: 9000 },
    storage: { rules: rules('storage.rules'), host: '127.0.0.1', port: 9199 },
  });
});
after(() => env.cleanup());

beforeEach(async () => {
  await Promise.all([env.clearFirestore(), env.clearDatabase(), env.clearStorage()]);
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    const seed = {
      'users/root': { role: 'super_admin', status: 'active' },
      'users/ann': { role: 'member', phone: '555', createdAt: NOW },
      'users/bob': { role: 'member' },
      'users/cat': { role: 'member' },
      'users/eve': { role: 'member' },
      'users/kid': { role: 'member', dateOfBirth: yearsAgo(10), isMinor: true },
      'users/teen': { role: 'member', dateOfBirth: yearsAgo(15), isMinor: false },
      'users/grown': { role: 'member', dateOfBirth: yearsAgo(30), isMinor: true },
      'users/typo': { role: 'member', dateOfBirth: '01/02/1980', isMinor: false },
      'users/typokid': { role: 'member', dateOfBirth: '01/02/2015', isMinor: true },
      'users/bad': { role: 'member', status: 'suspended', suspended: true },
      'familyGroups/A': {
        name: 'A',
        adminUid: 'ann',
        memberUids: ['ann', 'bob', 'connie', 'bad'],
        inviteCode: 'ABC234',
        connectedGroupIds: [],
        createdAt: NOW,
      },
      'familyGroups/B': {
        name: 'B',
        adminUid: 'cat',
        memberUids: ['cat'],
        inviteCode: 'XYZ234',
        connectedGroupIds: [],
        createdAt: NOW,
      },
      'familyMembers/ann__A': { uid: 'ann', groupId: 'A', role: 'admin', relationship: 'admin' },
      'familyMembers/bob__A': { uid: 'bob', groupId: 'A', role: 'member', relationship: 'cousin' },
      'familyMembers/bad__A': { uid: 'bad', groupId: 'A', role: 'member', relationship: 'cousin' },
      'familyMembers/cat__B': { uid: 'cat', groupId: 'B', role: 'admin', relationship: 'admin' },
      'inviteCodeIndex/ABC234': { groupId: 'A', groupName: 'A', adminUid: 'ann' },
      'inviteCodeIndex/XYZ234': { groupId: 'B', groupName: 'B', adminUid: 'cat' },
      'moments/m': { groupId: 'A', senderUid: 'ann', flagged: true, createdAt: NOW },
      'albums/al': { groupId: 'A', createdByUid: 'ann', mediaCount: 0, createdAt: NOW },
      'media/p': { albumId: 'al', groupId: 'A', uploaderUid: 'ann', uploadedAt: NOW },
      'connectRequests/A_B': {
        fromGroupId: 'A',
        toGroupId: 'B',
        requestedByUid: 'ann',
        status: 'pending',
      },
      'minorJoinRequests/r': { userUid: 'kid', groupId: 'A', status: 'pending', requestedAt: NOW },
      'callSessions/c': {
        groupId: 'A',
        callerUid: 'ann',
        receiverUid: 'bob',
        receiverUids: ['bob'],
        status: 'ringing',
        startedAt: NOW,
      },
      'conversations/ann__bob': {
        participantUids: ['ann', 'bob'],
        groupId: 'A',
        lastMessageText: 'hi',
      },
      'conversations/ann__bob/messages/x': { senderUid: 'ann', recipientUid: 'bob', text: 'hi' },
      'announcements/n': { groupId: 'A', authorUid: 'ann', title: 'Hi' },
      'doorbellEvents/d': { groupId: 'A', ringerUid: 'ann', status: 'ringing' },
    };
    await Promise.all(Object.entries(seed).map(([path, data]) => setDoc(doc(f, path), data)));
  });
});

const join = (uid, code, extra = {}) => {
  const f = db(uid);
  const batch = writeBatch(f);
  batch.update(doc(f, 'familyGroups/A'), { memberUids: arrayUnion(uid) });
  batch.set(doc(f, `familyMembers/${uid}__A`), {
    uid,
    groupId: 'A',
    role: 'member',
    relationship: 'cousin',
    relationshipPending: false,
    displayName: uid,
    joinedAt: NOW,
    ...(code ? { inviteCode: code } : {}),
    ...extra,
  });
  return batch.commit();
};

describe('accounts and roles', () => {
  test('nobody can make themselves an admin', async () => {
    await assertFails(updateDoc(at('eve', 'users/eve'), { role: 'super_admin' }));
    await assertFails(updateDoc(at('bad', 'users/bad'), { role: 'super_admin' }));
    await assertFails(setDoc(at('new', 'users/new'), { role: 'super_admin' }));
    await assertFails(setDoc(at('new', 'users/new'), { role: 'admin' }));
  });
  test('suspended people cannot lift their suspension or use the app', async () => {
    await assertFails(updateDoc(at('bad', 'users/bad'), { status: 'active', suspended: false }));
    await assertFails(getDoc(at('bad', 'familyGroups/A')));
    await assertFails(getDoc(at('bad', 'moments/m')));
    await assertSucceeds(getDoc(at('bad', 'users/bad')));
  });
  test('people save a small picture as text on their profile and family roster only', async () => {
    const photoURL = `data:image/jpeg;base64,${'A'.repeat(80 * 1024)}`;
    const save = (uid, whose) => {
      const f = at(uid, 'users/x').firestore;
      const batch = writeBatch(f);
      batch.update(doc(f, `users/${whose}`), { photoURL });
      batch.update(doc(f, `familyMembers/${whose}__A`), { photoURL });
      return batch.commit();
    };
    await assertSucceeds(save('ann', 'ann'));
    await assertFails(save('eve', 'ann'));
  });

  test('people can sign up and edit their own profile', async () => {
    await assertSucceeds(setDoc(at('new', 'users/new'), { role: 'member', status: 'active' }));
    await assertSucceeds(updateDoc(at('ann', 'users/ann'), { displayName: 'Ann', phone: '1' }));
    await assertFails(updateDoc(at('eve', 'users/ann'), { displayName: 'x' }));
  });
  test('profiles are private; super admins manage them', async () => {
    await assertFails(getDoc(at('bob', 'users/ann')));
    await assertFails(getDocs(collection(db('eve'), 'users')));
    await assertSucceeds(getDocs(collection(db('root'), 'users')));
    await assertSucceeds(updateDoc(at('root', 'users/bob'), { role: 'admin' }));
  });
});

describe('child protection', () => {
  test('a minor cannot join, even with the right code', async () => {
    await assertFails(join('kid', 'ABC234'));
    await assertFails(join('teen', 'ABC234'));
  });
  test('a minor cannot approve their own request', async () => {
    await assertFails(updateDoc(at('kid', 'minorJoinRequests/r'), { status: 'approved' }));
    await assertSucceeds(updateDoc(at('root', 'minorJoinRequests/r'), { status: 'approved' }));
  });
  test('a minor cannot edit their way to adulthood', async () => {
    await assertFails(updateDoc(at('kid', 'users/kid'), { isMinor: false }));
    await assertFails(
      updateDoc(at('kid', 'users/kid'), { isMinor: false, dateOfBirth: '1980-01-01' })
    );
    await assertFails(updateDoc(at('teen', 'users/teen'), { dateOfBirth: '1980-01-01' }));
    await assertSucceeds(updateDoc(at('kid', 'users/kid'), { displayName: 'Kid', isMinor: true }));
  });
  test('an unreadable birth date can be corrected, but not to stop being a minor', async () => {
    const correct = (uid, dateOfBirth) =>
      updateDoc(at(uid, `users/${uid}`), { dateOfBirth, isMinor: false });
    await assertFails(join('typo', 'ABC234'));
    await assertSucceeds(correct('typo', yearsAgo(40)));
    await assertSucceeds(join('typo', 'ABC234'));
    await assertFails(correct('typokid', yearsAgo(40)));
  });
  test('the flag can be cleared once the recorded birth date allows it', async () => {
    await assertSucceeds(updateDoc(at('grown', 'users/grown'), { isMinor: false }));
    await assertSucceeds(join('grown', 'ABC234'));
  });
  test('join requests are visible to their author and super admins only', async () => {
    const mine = (uid) =>
      getDocs(query(collection(db(uid), 'minorJoinRequests'), where('userUid', '==', 'kid')));
    await assertSucceeds(mine('kid'));
    await assertFails(mine('eve'));
    await assertFails(getDocs(collection(db('eve'), 'minorJoinRequests')));
    await assertSucceeds(getDocs(collection(db('root'), 'minorJoinRequests')));
    await assertSucceeds(
      addDoc(collection(db('kid'), 'minorJoinRequests'), {
        userUid: 'kid',
        groupId: 'B',
        status: 'pending',
      })
    );
    await assertFails(
      addDoc(collection(db('eve'), 'minorJoinRequests'), {
        userUid: 'eve',
        groupId: 'B',
        status: 'approved',
      })
    );
  });
  test('a super admin can add an approved minor', async () => {
    const f = db('root');
    const batch = writeBatch(f);
    batch.update(doc(f, 'familyGroups/A'), { memberUids: arrayUnion('kid') });
    batch.set(doc(f, 'familyMembers/kid__A'), {
      uid: 'kid',
      groupId: 'A',
      role: 'member',
      relationship: 'cousin',
    });
    await assertSucceeds(batch.commit());
  });
});

describe('family groups', () => {
  test('outsiders cannot read or list groups', async () => {
    await assertFails(getDoc(at('eve', 'familyGroups/A')));
    await assertFails(getDocs(collection(db('eve'), 'familyGroups')));
    await assertFails(
      getDocs(query(collection(db('eve'), 'familyGroups'), where('inviteCode', '==', 'ABC234')))
    );
    await assertFails(
      getDocs(query(collection(db('eve'), 'familyMembers'), where('groupId', '==', 'A')))
    );
    await assertFails(getDocs(collection(db('eve'), 'inviteCodeIndex')));
  });
  test('members see their own groups and roster', async () => {
    for (const uid of ['bob', 'connie']) {
      await assertSucceeds(
        getDocs(
          query(collection(db(uid), 'familyGroups'), where('memberUids', 'array-contains', uid))
        )
      );
      await assertSucceeds(
        getDocs(query(collection(db(uid), 'familyMembers'), where('groupId', '==', 'A')))
      );
    }
    await assertSucceeds(
      getDocs(query(collection(db('bob'), 'familyMembers'), where('uid', '==', 'bob')))
    );
  });
  test('joining needs the current invite code', async () => {
    await assertFails(join('eve'));
    await assertFails(join('eve', 'XYZ234'));
    await assertFails(join('eve', 'NOPE23'));
    await assertFails(join('eve', 'ABC234', { role: 'admin' }));
    await assertFails(updateDoc(at('eve', 'familyGroups/A'), { memberUids: arrayUnion('eve') }));
    await assertSucceeds(getDoc(at('eve', 'inviteCodeIndex/ABC234')));
    await assertSucceeds(getDoc(at('eve', 'familyMembers/eve__A')));
    await assertSucceeds(join('eve', 'ABC234'));
    await assertSucceeds(getDoc(at('eve', 'familyGroups/A')));
  });
  test('members cannot take over or change the group', async () => {
    await assertFails(updateDoc(at('bob', 'familyGroups/A'), { adminUid: 'bob' }));
    await assertFails(updateDoc(at('bob', 'familyGroups/A'), { name: 'Bob' }));
    await assertFails(updateDoc(at('bob', 'familyGroups/A'), { memberUids: ['bob'] }));
    await assertFails(updateDoc(at('bob', 'familyMembers/bob__A'), { role: 'admin' }));
    await assertFails(updateDoc(at('bob', 'familyMembers/ann__A'), { relationship: 'cousin' }));
    await assertFails(updateDoc(at('ann', 'familyGroups/A'), { memberUids: arrayUnion('eve') }));
  });
  test('members can set their relationship and leave', async () => {
    await assertSucceeds(updateDoc(at('bob', 'familyMembers/bob__A'), { relationship: 'sibling' }));
    const f = db('bob');
    const batch = writeBatch(f);
    batch.update(doc(f, 'familyGroups/A'), { memberUids: arrayRemove('bob') });
    batch.delete(doc(f, 'familyMembers/bob__A'));
    await assertSucceeds(batch.commit());
  });
  test('an admin can assign relationships and hand over', async () => {
    await assertSucceeds(
      updateDoc(at('ann', 'familyMembers/bob__A'), {
        relationship: 'parent',
        relationshipPending: false,
      })
    );
    await assertFails(updateDoc(at('ann', 'familyGroups/A'), { adminUid: 'eve' }));
    const f = db('ann');
    const batch = writeBatch(f);
    batch.update(doc(f, 'familyGroups/A'), { adminUid: 'bob' });
    batch.update(doc(f, 'familyMembers/bob__A'), {
      role: 'admin',
      relationship: 'admin',
      relationshipPending: false,
    });
    batch.update(doc(f, 'familyMembers/ann__A'), {
      role: 'member',
      relationship: 'cousin',
      relationshipPending: true,
    });
    await assertSucceeds(batch.commit());
    await assertSucceeds(
      setDoc(at('bob', 'inviteCodeIndex/ABC234'), { groupId: 'A', groupName: 'A', adminUid: 'bob' })
    );
  });
  // The writes the iPhone app makes, each as one all-or-nothing change.
  const write = (uid, ...steps) => {
    const f = db(uid);
    const batch = writeBatch(f);
    for (const [op, path, data] of steps) {
      if (op === 'delete') batch.delete(doc(f, path));
      else batch[op](doc(f, path), data);
    }
    return batch.commit();
  };
  const handOver = [
    'update',
    'familyMembers/bob__A',
    {
      role: 'admin',
      relationship: 'admin',
      relationshipPending: false,
    },
  ];
  const newCode = (group, code = 'NEW234') => [
    'set',
    `inviteCodeIndex/${code}`,
    { groupId: group, groupName: group, adminUid: 'ann' },
  ];
  const removeBob = [
    ['update', 'familyGroups/A', { memberUids: arrayRemove('bob'), inviteCode: 'NEW234' }],
    ['delete', 'familyMembers/bob__A'],
    ['delete', 'inviteCodeIndex/ABC234'],
    newCode('A'),
  ];

  test('an admin can hand over and leave in one step', async () => {
    const leave = ['update', 'familyGroups/A', { adminUid: 'bob', memberUids: arrayRemove('ann') }];
    await assertFails(
      write(
        'ann',
        ['update', 'familyGroups/A', { memberUids: arrayRemove('ann') }],
        ['delete', 'familyMembers/ann__A']
      )
    );
    await assertFails(
      write('ann', [
        'update',
        'familyGroups/A',
        { adminUid: 'eve', memberUids: arrayRemove('ann') },
      ])
    );
    await assertSucceeds(write('ann', leave, handOver, ['delete', 'familyMembers/ann__A']));
    await assertFails(getDoc(at('ann', 'familyGroups/A')));
    await assertSucceeds(updateDoc(at('bob', 'familyGroups/A'), { name: 'Bob runs it' }));
  });
  test('the last person can close the family, and its code stops working', async () => {
    await assertSucceeds(
      write(
        'cat',
        ['update', 'familyGroups/B', { archived: true }],
        ['delete', 'inviteCodeIndex/XYZ234']
      )
    );
    await assertFails(
      write(
        'eve',
        ['update', 'familyGroups/B', { memberUids: arrayUnion('eve') }],
        [
          'set',
          'familyMembers/eve__B',
          {
            uid: 'eve',
            groupId: 'B',
            role: 'member',
            relationship: 'cousin',
            inviteCode: 'XYZ234',
          },
        ]
      )
    );
  });
  test('an admin can remove someone, who cannot come back with the old code', async () => {
    await assertFails(
      write('bob', ['update', 'familyGroups/A', { memberUids: arrayRemove('connie') }])
    );
    await assertFails(write('cat', ...removeBob));
    await assertSucceeds(write('ann', ...removeBob));
    await assertFails(getDoc(at('bob', 'familyGroups/A')));
    await assertFails(getDoc(at('bob', 'moments/m')));
    await assertFails(join('bob', 'ABC234'));
    await assertSucceeds(join('bob', 'NEW234'));
  });
  test('a new code must be saved with its lookup entry and only by the admin', async () => {
    const change = (code) => ['update', 'familyGroups/A', { inviteCode: code }];
    await assertFails(write('ann', change('NEW234')));
    await assertFails(write('ann', change('XYZ234')));
    await assertFails(write('ann', change('new'), newCode('A', 'new')));
    await assertFails(write('bob', change('NEW234'), newCode('A')));
    await assertSucceeds(write('ann', change('NEW234'), newCode('A')));
  });

  test('anyone can found and delete their own group', async () => {
    const f = db('eve');
    const batch = writeBatch(f);
    batch.set(doc(f, 'familyGroups/E'), {
      name: 'E',
      adminUid: 'eve',
      memberUids: ['eve'],
      inviteCode: 'EEE234',
      connectedGroupIds: [],
      createdAt: NOW,
    });
    batch.set(doc(f, 'familyMembers/eve__E'), {
      uid: 'eve',
      groupId: 'E',
      role: 'admin',
      relationship: 'admin',
    });
    batch.set(doc(f, 'inviteCodeIndex/EEE234'), { groupId: 'E', groupName: 'E', adminUid: 'eve' });
    await assertSucceeds(batch.commit());
    const gone = writeBatch(f);
    gone.delete(doc(f, 'familyGroups/E'));
    gone.delete(doc(f, 'familyMembers/eve__E'));
    gone.delete(doc(f, 'inviteCodeIndex/EEE234'));
    await assertSucceeds(gone.commit());
  });
  test('invite codes cannot be hijacked', async () => {
    await assertFails(
      setDoc(at('cat', 'inviteCodeIndex/ABC234'), { groupId: 'B', groupName: 'B', adminUid: 'cat' })
    );
    await assertFails(
      setDoc(at('eve', 'inviteCodeIndex/NEW234'), { groupId: 'A', groupName: 'A', adminUid: 'eve' })
    );
  });
});

describe('connecting families', () => {
  test('only the two admins can see and act on a request', async () => {
    await assertFails(getDoc(at('eve', 'connectRequests/A_B')));
    await assertFails(getDocs(collection(db('eve'), 'connectRequests')));
    await assertSucceeds(
      getDocs(
        query(
          collection(db('cat'), 'connectRequests'),
          where('toGroupId', '==', 'B'),
          where('status', '==', 'pending')
        )
      )
    );
    await assertFails(updateDoc(at('ann', 'connectRequests/A_B'), { status: 'accepted' }));
    await assertFails(updateDoc(at('cat', 'connectRequests/A_B'), { status: 'accepted' }));
    await assertSucceeds(updateDoc(at('cat', 'connectRequests/A_B'), { status: 'rejected' }));
    await assertSucceeds(
      setDoc(at('ann', 'connectRequests/A_B'), {
        fromGroupId: 'A',
        toGroupId: 'B',
        requestedByUid: 'ann',
        status: 'pending',
      })
    );
  });
  test('only a group admin can send one', async () => {
    const send = (uid) =>
      setDoc(at(uid, 'connectRequests/B_A'), {
        fromGroupId: 'B',
        toGroupId: 'A',
        requestedByUid: uid,
        status: 'pending',
      });
    await assertSucceeds(getDoc(at('cat', 'connectRequests/B_A')));
    await assertFails(send('eve'));
    await assertSucceeds(send('cat'));
  });
});

describe('shared family content', () => {
  test('outsiders see nothing', async () => {
    for (const path of [
      'moments/m',
      'albums/al',
      'media/p',
      'callSessions/c',
      'announcements/n',
      'doorbellEvents/d',
    ]) {
      await assertFails(getDoc(at('eve', path)));
    }
    for (const name of ['moments', 'albums', 'media', 'callSessions', 'announcements']) {
      await assertFails(getDocs(collection(db('eve'), name)));
      await assertFails(getDocs(query(collection(db('eve'), name), where('groupId', '==', 'A'))));
    }
  });
  test("members can run the apps' own queries", async () => {
    const f = db('bob');
    const run = (name, ...parts) => assertSucceeds(getDocs(query(collection(f, name), ...parts)));
    await run('moments', where('groupId', '==', 'A'), orderBy('createdAt', 'desc'), limit(100));
    await run('albums', where('groupId', '==', 'A'), orderBy('createdAt', 'desc'));
    await run('media', where('albumId', '==', 'al'), orderBy('uploadedAt', 'desc'));
    await run('callSessions', where('groupId', '==', 'A'), orderBy('startedAt', 'desc'));
    await run('callSessions', where('receiverUid', '==', 'bob'), limit(20));
    await run(
      'callSessions',
      where('receiverUids', 'array-contains', 'bob'),
      orderBy('startedAt', 'desc')
    );
    await run('announcements', where('groupId', '==', 'A'));
    await run('doorbellEvents', where('groupId', '==', 'A'));
    await run('announcements/n/rsvps');
    await assertSucceeds(
      getDocs(query(collection(db('ann'), 'announcements'), where('groupId', 'in', ['A'])))
    );
  });
  test('relatives can answer the doorbell "later" and then "coming"', async () => {
    const answer = { acknowledgedByUid: 'bob', acknowledgedByName: 'Bob', acknowledgedAt: NOW };
    await assertSucceeds(updateDoc(at('bob', 'doorbellEvents/d'), answer));
    await assertSucceeds(
      updateDoc(at('bob', 'doorbellEvents/d'), { ...answer, status: 'acknowledged' })
    );
    await assertFails(updateDoc(at('eve', 'doorbellEvents/d'), answer));
  });
  test('public news is for adults on FamilyLine, family news stays in the family', async () => {
    const news = (extra) => ({
      groupId: 'A',
      authorUid: 'ann',
      title: 'Hi',
      createdAt: Date.now(),
      ...extra,
    });
    const post = (uid, id, extra) =>
      setDoc(at(uid, `announcements/${id}`), news({ authorUid: uid, ...extra }));
    const publicList = (uid) =>
      getDocs(
        query(
          collection(db(uid), 'announcements'),
          where('visibility', '==', 'everyone'),
          orderBy('createdAt', 'desc'),
          limit(50)
        )
      );

    await assertSucceeds(post('ann', 'pub', { visibility: 'everyone' }));
    await assertSucceeds(post('ann', 'fam', { visibility: 'family' }));
    await assertSucceeds(getDoc(at('eve', 'announcements/pub')));
    await assertSucceeds(publicList('eve'));
    await assertFails(getDoc(at('eve', 'announcements/fam')));
    await assertFails(getDocs(collection(db('eve'), 'announcements')));
    await assertFails(getDocs(collection(db('eve'), 'announcements/pub/rsvps')));
    await assertFails(
      setDoc(at('eve', 'announcements/pub/rsvps/eve'), { uid: 'eve', status: 'yes' })
    );

    for (const uid of ['kid', 'teen', 'bad']) {
      await assertFails(publicList(uid));
      await assertFails(getDoc(at(uid, 'announcements/pub')));
    }

    await assertFails(post('eve', 'x', { visibility: 'everyone' }));
    await assertFails(post('ann', 'x', { visibility: 'anything' }));
    await assertFails(post('ann', 'x', { visibility: 'everyone', originAnnouncementId: 'n' }));
    await assertFails(
      post('ann', 'x', { visibility: 'everyone', createdAt: Date.now() + 86400000 })
    );
    await assertFails(updateDoc(at('bob', 'announcements/fam'), { visibility: 'everyone' }));
  });
  test('a minor in a family can only post to the family', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), 'familyMembers/teen__A'), { uid: 'teen', groupId: 'A' })
    );
    const post = (id, visibility) =>
      setDoc(at('teen', `announcements/${id}`), {
        groupId: 'A',
        authorUid: 'teen',
        title: 'Hi',
        createdAt: Date.now(),
        visibility,
      });
    await assertFails(post('t1', 'everyone'));
    await assertSucceeds(post('t2', 'family'));
    await assertFails(updateDoc(at('teen', 'announcements/t2'), { visibility: 'everyone' }));
  });
  test('posting is for members, as themselves', async () => {
    const post = (uid, senderUid) =>
      addDoc(collection(db(uid), 'moments'), { groupId: 'A', senderUid, createdAt: NOW });
    await assertFails(post('eve', 'eve'));
    await assertFails(post('bob', 'ann'));
    await assertSucceeds(post('bob', 'bob'));
    await assertFails(updateDoc(at('ann', 'moments/m'), { flagged: false }));
    await assertSucceeds(updateDoc(at('root', 'moments/m'), { flagged: false }));
  });
  test("members can add photos to someone else's album", async () => {
    await assertSucceeds(
      addDoc(collection(db('bob'), 'media'), { albumId: 'al', groupId: 'A', uploaderUid: 'bob' })
    );
    await assertSucceeds(updateDoc(at('bob', 'albums/al'), { mediaCount: increment(1) }));
    await assertFails(updateDoc(at('bob', 'albums/al'), { name: 'Mine' }));
    await assertFails(
      addDoc(collection(db('eve'), 'media'), { albumId: 'al', groupId: 'A', uploaderUid: 'eve' })
    );
  });
  test('the doorbell can be answered but not rewritten', async () => {
    await assertSucceeds(updateDoc(at('bob', 'doorbellEvents/d'), { status: 'acknowledged' }));
    await assertFails(updateDoc(at('bob', 'doorbellEvents/d'), { ringerUid: 'bob' }));
  });
});

describe('private chat', () => {
  const messages = (uid) => getDocs(collection(db(uid), 'conversations/ann__bob/messages'));
  test('only the two people in it can read a chat', async () => {
    await assertSucceeds(messages('ann'));
    await assertFails(messages('connie'));
    await assertFails(messages('eve'));
    await assertFails(messages('root'));
  });
  test('the inbox lists only your own chats', async () => {
    const inbox = (uid, who = uid) =>
      getDocs(
        query(collection(db(uid), 'conversations'), where('participantUids', 'array-contains', who))
      );
    const mine = await assertSucceeds(inbox('bob'));
    assert.deepEqual(
      mine.docs.map((d) => d.id),
      ['ann__bob']
    );
    assert.equal((await assertSucceeds(inbox('eve'))).size, 0);
    await assertFails(inbox('eve', 'ann'));
    await assertFails(inbox('bad'));
    await assertFails(getDocs(collection(db('bob'), 'conversations')));
  });
  test('members can start and continue a chat', async () => {
    const start = (uid, peer, id) =>
      setDoc(at(uid, `conversations/${id}`), { participantUids: [uid, peer].sort(), groupId: 'A' });
    await assertSucceeds(getDoc(at('ann', 'conversations/ann__connie')));
    await assertSucceeds(start('ann', 'connie', 'ann__connie'));
    await assertFails(start('ann', 'eve', 'ann__eve'));
    await assertSucceeds(
      addDoc(collection(db('bob'), 'conversations/ann__bob/messages'), {
        senderUid: 'bob',
        recipientUid: 'ann',
        type: 'text',
        text: 'yo',
        read: false,
      })
    );
  });
});

describe('calls', () => {
  const ring = (uid, receiverUid, groupId = 'A') =>
    addDoc(collection(db(uid), 'callSessions'), {
      groupId,
      callerUid: uid,
      receiverUid,
      receiverUids: [receiverUid],
      status: 'ringing',
    });
  test('calls stay inside the family', async () => {
    await assertSucceeds(ring('ann', 'bob'));
    await assertFails(ring('eve', 'ann'));
    await assertFails(ring('ann', 'eve'));
    await assertSucceeds(updateDoc(at('bob', 'callSessions/c'), { status: 'active' }));
    await assertFails(updateDoc(at('connie', 'callSessions/c'), { status: 'ended' }));
    await assertFails(updateDoc(at('bob', 'callSessions/c'), { callerUid: 'bob' }));
  });
  test('someone in two families gets the calls and the bell of both', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      updateDoc(doc(ctx.firestore(), 'familyGroups/B'), { memberUids: ['cat', 'bob'] })
    );
    await assertSucceeds(ring('ann', 'bob'));
    await assertSucceeds(ring('cat', 'bob', 'B'));
    const f = db('bob');
    const calls = query(collection(f, 'callSessions'), where('receiverUid', '==', 'bob'));
    assert.equal((await assertSucceeds(getDocs(calls))).size, 3);
    for (const [uid, groupId] of [
      ['ann', 'A'],
      ['cat', 'B'],
    ]) {
      await assertSucceeds(
        addDoc(collection(db(uid), 'doorbellEvents'), {
          groupId,
          ringerUid: uid,
          ringerName: uid,
          createdAt: Date.now(),
          status: 'ringing',
        })
      );
      const bell = query(collection(f, 'doorbellEvents'), where('groupId', '==', groupId));
      assert.ok((await assertSucceeds(getDocs(bell))).size > 0);
    }
    await assertFails(ring('ann', 'cat'));
  });
  describe('to someone outside the family', () => {
    const ANN = '+15145550142';
    const CAT = '+15145550177';
    const list = (uid, number, extra = {}, token) => {
      const f = env.authenticatedContext(uid, token).firestore();
      const batch = writeBatch(f);
      batch.set(doc(f, `phoneDirectory/${number}`), { uid, displayName: uid, ...extra });
      batch.update(doc(f, `users/${uid}`), { directoryNumber: number });
      return batch.commit();
    };
    const dial = (uid, receiverUid, receiverNumber, extra = {}) =>
      addDoc(collection(db(uid), 'callSessions'), {
        groupId: '',
        callerUid: uid,
        receiverUid,
        receiverUids: [receiverUid],
        receiverNumber,
        status: 'ringing',
        ...extra,
      });

    test('anyone who knows an adult’s number can call it', async () => {
      await assertSucceeds(list('cat', CAT));
      await assertSucceeds(getDoc(at('ann', `phoneDirectory/${CAT}`)));
      const call = await assertSucceeds(dial('ann', 'cat', CAT));
      await assertSucceeds(updateDoc(at('cat', call.path), { status: 'active' }));
      await assertFails(getDoc(at('eve', call.path)));
      // Knowing who they are is not enough.
      await assertFails(dial('ann', 'cat', ANN));
      await assertFails(dial('ann', 'eve', CAT));
      await assertFails(dial('cat', 'cat', CAT));
    });
    test('the number a caller shows is their own', async () => {
      await list('cat', CAT);
      await assertFails(dial('ann', 'cat', CAT, { callerNumber: CAT }));
      await list('ann', ANN);
      await assertSucceeds(dial('ann', 'cat', CAT, { callerNumber: ANN }));
    });
    test('blocked and suspended people cannot call', async () => {
      await list('cat', CAT);
      await assertFails(dial('bad', 'cat', CAT));
      await updateDoc(at('cat', 'users/cat'), { 'blockedPeople.ann': 'Ann' });
      await assertFails(dial('ann', 'cat', CAT));
    });
    test('children are left out', async () => {
      await list('cat', CAT);
      for (const child of ['kid', 'teen']) {
        await assertFails(list(child, ANN));
        await assertFails(getDoc(at(child, `phoneDirectory/${CAT}`)));
        await assertFails(dial(child, 'cat', CAT));
      }
      // Even one listed before their age was known.
      await updateDoc(at('cat', 'users/cat'), { isMinor: true });
      await assertFails(dial('ann', 'cat', CAT));
    });
    test('the directory cannot be listed or filled in for others', async () => {
      await list('cat', CAT);
      await assertFails(getDocs(collection(db('ann'), 'phoneDirectory')));
      await assertFails(getDoc(at(null, `phoneDirectory/${CAT}`)));
      await assertFails(list('ann', ANN, { uid: 'bob' }));
      await assertFails(list('ann', '5145550142'));
      await assertFails(
        setDoc(at('ann', `phoneDirectory/${ANN}`), { uid: 'ann', displayName: 'Ann' })
      );
      await assertFails(deleteDoc(at('ann', `phoneDirectory/${CAT}`)));
    });
    test('a number belongs to one person until they stop using it', async () => {
      await list('cat', CAT);
      await assertFails(list('ann', CAT));
      await assertSucceeds(list('cat', CAT, { displayName: 'Cat' }));
      // Signing in with the number proves whose it is.
      await assertSucceeds(list('eve', CAT, {}, { phone_number: CAT }));
      await assertFails(dial('ann', 'cat', CAT));
      await updateDoc(at('eve', 'users/eve'), { directoryNumber: '' });
      await assertFails(dial('ann', 'eve', CAT));
      await assertSucceeds(list('ann', CAT));
      await assertSucceeds(deleteDoc(at('ann', `phoneDirectory/${CAT}`)));
    });
  });
  test('only the two callers can use the call signals', async () => {
    const r = (uid, path) => dbRef(as(uid).database(), path);
    await assertFails(set(r('eve', 'calls/1/offer'), 'x'));
    await assertSucceeds(set(r('ann', 'calls/1/participants'), { ann: true, bob: true }));
    await assertSucceeds(set(r('ann', 'calls/1/offer'), 'offer'));
    await assertSucceeds(get(r('bob', 'calls/1/offer')));
    await assertSucceeds(set(r('bob', 'calls/1/answer'), 'answer'));
    await assertSucceeds(set(r('bob', 'calls/1/candidates/bob/k'), 'ice'));
    await assertFails(set(r('bob', 'calls/1/candidates/ann/k'), 'ice'));
    await assertSucceeds(set(r('bob', 'calls/1/camera/bob'), true));
    await assertSucceeds(get(r('ann', 'calls/1/camera')));
    await assertFails(set(r('eve', 'calls/1/camera/bob'), false));
    await assertFails(get(r('eve', 'calls/1/offer')));
    await assertFails(set(r('eve', 'calls/1/offer'), 'hijack'));
    await assertFails(set(r('eve', 'calls/1/participants/eve'), true));
    await assertFails(set(r('bob', 'calls/1/participants/eve'), true));
    await assertFails(remove(r('eve', 'calls/1')));
    await assertFails(get(r('eve', 'calls')));
    await assertSucceeds(remove(r('bob', 'calls/1')));
    await assertSucceeds(get(r('ann', 'calls/1/answer')));
  });
  test('people on a family call reach each other, and nobody else does', async () => {
    const r = (uid, path) => dbRef(as(uid).database(), path);
    // Ann calls Bob and Cat, and introduces them to each other.
    await assertSucceeds(set(r('ann', 'calls/b/participants'), { ann: true, bob: true }));
    await assertSucceeds(set(r('ann', 'calls/c/participants'), { ann: true, cat: true }));
    await assertSucceeds(set(r('bob', 'calls/b/group/bob'), true));
    const introduce = (call, about, starts) =>
      set(r('ann', `calls/${call}/people/${about}`), { name: about, call: 'bc', starts });
    await assertSucceeds(introduce('b', 'cat', true));
    await assertSucceeds(introduce('c', 'bob', false));
    await assertSucceeds(get(r('bob', 'calls/b/people')));
    await assertFails(get(r('cat', 'calls/b/people')));
    await assertFails(set(r('eve', 'calls/b/people/eve'), { name: 'eve', call: 'x' }));
    // Cat waits at a place that Bob is still to make.
    await assertSucceeds(get(r('cat', 'calls/bc/offer')));
    await assertSucceeds(set(r('bob', 'calls/bc/participants'), { bob: true, cat: true }));
    await assertSucceeds(set(r('bob', 'calls/bc/offer'), 'offer'));
    await assertSucceeds(set(r('cat', 'calls/bc/answer'), 'answer'));
    await assertFails(get(r('eve', 'calls/bc/offer')));
  });
});

describe('phones that ring', () => {
  const phone = 'ab'.repeat(32);
  const register = (uid, extra = {}, token = phone) =>
    setDoc(at(uid, `voipTokens/${token}`), {
      uid,
      environment: 'production',
      updatedAt: NOW,
      ...extra,
    });

  test('people register their own phone, and nobody can read it back', async () => {
    await assertSucceeds(register('bob'));
    await assertSucceeds(register('bob'));
    await assertFails(getDoc(at('bob', `voipTokens/${phone}`)));
    await assertFails(getDocs(collection(db('eve'), 'voipTokens')));
    await assertFails(register('eve', { uid: 'bob' }));
    await assertFails(register('bad'));
    await assertFails(register(null));
  });
  test('only a real token is accepted', async () => {
    await assertFails(register('bob', {}, 'short'));
    await assertFails(register('bob', { environment: 'other' }));
    await assertFails(register('bob', { note: 'x' }));
  });
  test('an Android phone registers the longer token it gets from Google', async () => {
    const android = `cX3_a-9:APA91b${'Zz0-_'.repeat(26)}`;
    await assertSucceeds(register('bob', { environment: 'android' }, android));
    await assertFails(register('bob', { environment: 'android' }));
    await assertFails(register('bob', { environment: 'production' }, android));
  });
  test('a shared phone passes to the next person who signs in', async () => {
    await register('bob');
    await assertFails(deleteDoc(at('ann', `voipTokens/${phone}`)));
    await assertSucceeds(register('ann'));
    await assertFails(deleteDoc(at('bob', `voipTokens/${phone}`)));
    await assertSucceeds(deleteDoc(at('ann', `voipTokens/${phone}`)));
  });
});

describe('files', () => {
  const file = (uid, path) => fileRef(as(uid).storage(), path);
  const put = (uid, path, contentType = 'image/jpeg') =>
    uploadBytes(file(uid, path), new Uint8Array([1, 2, 3]), { contentType });
  const read = (uid, path) => getBytes(file(uid, path));

  test('family files are for the family', async () => {
    for (const path of ['moments/A/1.jpg', 'gallery/A/al/1.jpg', 'moments/A/bob/2.jpg']) {
      await assertSucceeds(put('bob', path));
      await assertSucceeds(read('ann', path));
      await assertSucceeds(read('connie', path));
      await assertFails(read('eve', path));
      await assertFails(put('ann', path));
      await assertFails(deleteObject(file('ann', path)));
    }
    await assertFails(put('eve', 'moments/A/3.jpg'));
    await assertSucceeds(put('bob', 'announcements/A/bob/1.jpg'));
    await assertFails(put('bob', 'announcements/A/ann/1.jpg'));
    await assertSucceeds(deleteObject(file('root', 'moments/A/1.jpg')));
  });
  test('chat files are for the two people in the chat', async () => {
    await assertSucceeds(put('ann', 'chats/ann__bob/voice/1.m4a', 'audio/mp4'));
    await assertSucceeds(read('bob', 'chats/ann__bob/voice/1.m4a'));
    await assertFails(read('connie', 'chats/ann__bob/voice/1.m4a'));
    await assertFails(put('eve', 'chats/ann__bob/media/1.jpg'));
  });
  test('website recordings are accepted in every format browsers produce', async () => {
    await assertSucceeds(put('bob', 'moments/A/bob/1.webm', 'video/webm'));
    await assertSucceeds(put('bob', 'moments/A/bob/2.mp4', 'video/mp4'));
    await assertSucceeds(put('ann', 'chats/ann__bob/voice/2.webm', 'audio/webm'));
    await assertSucceeds(put('ann', 'chats/ann__bob/voice/3.m4a', 'audio/mp4'));
  });
  test('profile photos can be changed only by their owner', async () => {
    await assertSucceeds(put('ann', 'users/ann/avatar.jpg'));
    await assertSucceeds(put('ann', 'users/ann/avatar.jpg'));
    await assertFails(put('eve', 'users/ann/avatar.jpg'));
  });
  test('only media can be stored, and nowhere else', async () => {
    await assertFails(put('bob', 'moments/A/x.html', 'text/html'));
    await assertFails(put('bob', 'moments/A/x.svg', 'image/svg+xml'));
    await assertFails(put('bob', 'other/x.jpg'));
    await assertFails(read(null, 'users/ann/avatar.jpg'));
  });
});

describe('reporting and blocking', () => {
  const report = (extra = {}) => ({
    reporterUid: 'bob',
    reason: 'bullying',
    note: '',
    status: 'open',
    createdAt: NOW,
    targetType: 'message',
    targetId: 'x',
    reportedUid: 'ann',
    reportedName: 'Ann',
    groupId: 'A',
    text: 'hi',
    mediaUrl: '',
    mediaType: '',
    ...extra,
  });
  const send = (uid, extra) => addDoc(collection(db(uid), 'reports'), report(extra));
  const block = (uid, other) =>
    updateDoc(at(uid, `users/${uid}`), { [`blockedPeople.${other}`]: other });

  test('members send reports that only super admins can read', async () => {
    const sent = await assertSucceeds(send('bob'));
    await assertFails(getDoc(at('bob', sent.path)));
    await assertFails(getDoc(at('ann', sent.path)));
    await assertFails(updateDoc(at('ann', sent.path), { status: 'handled' }));
    await assertSucceeds(getDocs(collection(db('root'), 'reports')));
    await assertSucceeds(updateDoc(at('root', sent.path), { status: 'handled' }));
  });
  test('reports cannot be forged or oversized', async () => {
    await assertFails(send('bob', { reporterUid: 'cat' }));
    await assertFails(send('bob', { reportedUid: 'bob' }));
    await assertFails(send('bob', { status: 'handled' }));
    await assertFails(send('bob', { text: 'x'.repeat(2001) }));
    await assertFails(send(null));
  });
  test('a blocked person cannot call or message', async () => {
    const call = (uid, other) =>
      addDoc(collection(db(uid), 'callSessions'), {
        groupId: 'A',
        callerUid: uid,
        receiverUid: other,
        receiverUids: [other],
        status: 'ringing',
        startedAt: NOW,
      });
    const message = (uid, other) =>
      addDoc(collection(db(uid), 'conversations/ann__bob/messages'), {
        senderUid: uid,
        recipientUid: other,
        type: 'text',
        text: 'hi',
        createdAt: NOW,
        read: false,
      });
    await assertSucceeds(call('ann', 'bob'));
    await assertSucceeds(message('ann', 'bob'));
    await assertSucceeds(block('bob', 'ann'));
    await assertFails(call('ann', 'bob'));
    await assertFails(message('ann', 'bob'));
    await assertSucceeds(message('bob', 'ann'));
    // Nobody can see who blocked them.
    await assertFails(getDoc(at('ann', 'users/bob')));
  });
});
