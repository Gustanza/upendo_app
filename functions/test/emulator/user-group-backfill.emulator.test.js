// backfillUserGroupMeta against the Firestore emulator (admin SDK, no rules).
// Run with:  npm run test:emulator
const { test, describe, before, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const PROJECT_ID = 'demo-moyo-test';
const hasEmulator = !!process.env.FIRESTORE_EMULATOR_HOST;

const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { runBackfillOnce, backfillUserGroupMeta, MARKER_PATH } = require('../../interactions/userGroupMeta');

let db;

async function clearFirestore() {
  const host = process.env.FIRESTORE_EMULATOR_HOST;
  await fetch(`http://${host}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`, { method: 'DELETE' });
}

describe('backfillUserGroupMeta (Firestore emulator)', { skip: !hasEmulator && 'FIRESTORE_EMULATOR_HOST not set' }, () => {
  before(() => {
    if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
    db = getFirestore();
  });
  beforeEach(clearFirestore);

  test('fills legacy groups once, then only reads the marker on later calls', async () => {
    const g = db.collection('userGroups').doc('g1');
    await g.set({ name: 'G1', memberCount: 2 });
    await g.collection('members').doc('bob').set({ joinedAt: Timestamp.now() });
    await g.collection('members').doc('alice').set({ joinedAt: Timestamp.now() });
    await g.collection('messages').doc('m1').set({ senderId: 'bob', createdAt: Timestamp.fromMillis(5000) });

    const first = await runBackfillOnce(db);
    assert.equal(first.skipped, false);
    assert.equal(first.scanned, 1);
    assert.equal(first.updated, 1);
    const after = (await g.get()).data();
    assert.deepEqual(after.memberUids, ['alice', 'bob']);
    assert.equal(after.lastActivityAt.toMillis(), 5000);
    assert.ok((await db.doc(MARKER_PATH).get()).exists);

    // A group that drifted after the marker is NOT re-scanned: the second
    // call doesn't read groups at all (the triggers keep them current).
    await g.update({ memberUids: ['stale'] });
    const second = await runBackfillOnce(db);
    assert.deepEqual(second, { skipped: true, scanned: 0, updated: 0, failed: 0 });
    assert.deepEqual((await g.get()).data().memberUids, ['stale']);

    // force re-runs it.
    const forced = await runBackfillOnce(db, { force: true });
    assert.equal(forced.skipped, false);
    assert.equal(forced.updated, 1);
    assert.deepEqual((await g.get()).data().memberUids, ['alice', 'bob']);
  });

  test('the callable is admin-only: signed out or non-admin → permission-denied, no writes', async () => {
    const g = db.collection('userGroups').doc('g1');
    await g.set({ name: 'G1', memberCount: 1 });
    await g.collection('members').doc('bob').set({ joinedAt: Timestamp.now() });
    await db.doc('admins/boss@example.com').set({ email: 'boss@example.com' });

    const denied = [
      ['signed out', undefined],
      ['non-admin', { uid: 'u1', token: { email: 'user@example.com', email_verified: true } }],
      ['admin email, unverified', { uid: 'u2', token: { email: 'boss@example.com', email_verified: false } }],
    ];
    for (const [label, auth] of denied) {
      await assert.rejects(
        backfillUserGroupMeta.run({ auth, data: { force: true } }),
        (e) => e.code === 'permission-denied',
        label,
      );
    }
    assert.equal((await g.get()).data().memberUids, undefined);
    assert.equal((await db.doc(MARKER_PATH).get()).exists, false);

    const ok = await backfillUserGroupMeta.run({
      auth: { uid: 'u3', token: { email: 'Boss@Example.com', email_verified: true } },
      data: {},
    });
    assert.equal(ok.updated, 1);
    assert.deepEqual((await g.get()).data().memberUids, ['bob']);
  });
});
