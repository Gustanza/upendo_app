// Pure-logic tests for the user group unread-badge fields — no emulator:  npm test
const { test, describe } = require('node:test');
const assert = require('node:assert/strict');
const { Timestamp, FieldValue } = require('firebase-admin/firestore');

const { latestTimestamp, userGroupMetaPatch } = require('../../interactions/userGroupMeta');
const { memberChangePatch } = require('../../interactions/scopedFeeds');

const ts = (ms) => Timestamp.fromMillis(ms);

describe('latestTimestamp', () => {
  test('picks the later one; tolerates missing values', () => {
    assert.equal(latestTimestamp(ts(1), ts(2)).toMillis(), 2);
    assert.equal(latestTimestamp(ts(5), ts(2)).toMillis(), 5);
    assert.equal(latestTimestamp(null, ts(2)).toMillis(), 2);
    assert.equal(latestTimestamp(ts(3), undefined).toMillis(), 3);
    assert.equal(latestTimestamp(null, null), null);
    // A non-Timestamp createdAt (bad data) is ignored.
    assert.equal(latestTimestamp('2026-01-01', ts(2)).toMillis(), 2);
  });
});

describe('userGroupMetaPatch', () => {
  test('a legacy group gets memberUids (sorted, deduplicated) and lastActivityAt', () => {
    const patch = userGroupMetaPatch({ name: 'G' }, ['bob', 'alice', 'bob'], ts(1000));
    assert.deepEqual(patch.memberUids, ['alice', 'bob']);
    assert.equal(patch.lastActivityAt.toMillis(), 1000);
  });

  test('already up to date → null (idempotent: no write)', () => {
    const existing = { memberUids: ['bob', 'alice'], lastActivityAt: ts(1000) };
    assert.equal(userGroupMetaPatch(existing, ['alice', 'bob'], ts(1000)), null);
    // A newer lastActivityAt from the trigger is never moved backwards.
    assert.equal(userGroupMetaPatch({ ...existing, lastActivityAt: ts(5000) }, ['alice', 'bob'], ts(1000)), null);
  });

  test('stale member list is replaced by the exact one', () => {
    const patch = userGroupMetaPatch({ memberUids: ['alice', 'gone'], lastActivityAt: ts(9) }, ['alice', 'carol'], ts(9));
    assert.deepEqual(patch, { memberUids: ['alice', 'carol'] });
  });

  test('no posts/messages → lastActivityAt left alone; no members → empty array', () => {
    assert.deepEqual(userGroupMetaPatch({}, [], null), { memberUids: [] });
    assert.equal(userGroupMetaPatch({ memberUids: [] }, [], null), null);
  });

  test('ignores junk ids and missing existing data', () => {
    assert.deepEqual(userGroupMetaPatch(undefined, ['a', '', null], null), { memberUids: ['a'] });
  });
});

describe('memberChangePatch', () => {
  test('join: memberCount +1 and arrayUnion(uid); leave: -1 and arrayRemove(uid)', () => {
    const join = memberChangePatch('bob', 1, true);
    assert.ok(join.memberCount.isEqual(FieldValue.increment(1)));
    assert.ok(join.memberUids.isEqual(FieldValue.arrayUnion('bob')));
    const leave = memberChangePatch('bob', -1, false);
    assert.ok(leave.memberCount.isEqual(FieldValue.increment(-1)));
    assert.ok(leave.memberUids.isEqual(FieldValue.arrayRemove('bob')));
  });

  test('memberUids follows the member doc, not the (possibly stale) event', () => {
    // join → leave → rejoin, with the leave event delivered last: the uid
    // is a member now, so it must stay in memberUids.
    const lateLeave = memberChangePatch('bob', -1, true);
    assert.ok(lateLeave.memberCount.isEqual(FieldValue.increment(-1)));
    assert.ok(lateLeave.memberUids.isEqual(FieldValue.arrayUnion('bob')));
    // join → leave with the join delivered last: not a member any more.
    const lateJoin = memberChangePatch('bob', 1, false);
    assert.ok(lateJoin.memberUids.isEqual(FieldValue.arrayRemove('bob')));
  });
});
