import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ownPeople, peopleToUnlink, rosterSummary } from '../src/lib/families.ts';

const family = (id, adminUid, memberUids, connectedGroupIds = []) => ({
  id,
  adminUid,
  memberUids,
  connectedGroupIds,
});
const belongs = (groupId, ...uids) => uids.map((uid) => ({ groupId, uid }));

const A = family('A', 'ann', ['ann', 'bob', 'cat', 'dan', 'old'], ['B']);
const B = family('B', 'cat', ['cat', 'dan', 'ann', 'bob', 'old'], ['A']);
const memberships = [...belongs('A', 'ann', 'bob'), ...belongs('B', 'cat', 'dan')];

test('a family’s own people are its members and its admin', () => {
  assert.deepEqual([...ownPeople(A, memberships)], ['ann', 'bob']);
  assert.deepEqual([...ownPeople(A, [])], ['ann']);
});

test('unlinking takes out only the other family', () => {
  assert.deepEqual(peopleToUnlink(A, B, [A, B], memberships), ['cat', 'dan']);
  assert.deepEqual(peopleToUnlink(B, A, [A, B], memberships), ['ann', 'bob']);
});

test('someone who belongs to both families stays in both', () => {
  const both = [...memberships, ...belongs('A', 'dan')];
  assert.deepEqual(peopleToUnlink(A, B, [A, B], both), ['cat']);
});

test('someone who is also in another linked family stays', () => {
  const C = family('C', 'dan', ['dan', 'ann', 'bob'], ['A']);
  const linked = { ...A, connectedGroupIds: ['B', 'C'] };
  assert.deepEqual(peopleToUnlink(linked, B, [linked, B, C], memberships), ['cat']);
});

test('people with no family record are never taken out', () => {
  assert.ok(!peopleToUnlink(A, B, [A, B], memberships).includes('old'));
});

test('the summary separates linked people', () => {
  assert.equal(rosterSummary(A, memberships), '2 people, plus 3 from linked families');
  assert.equal(rosterSummary(family('D', 'eve', ['eve']), []), '1 person');
});
