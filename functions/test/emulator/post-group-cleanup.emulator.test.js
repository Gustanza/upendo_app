// removeDeletedPostFromPostGroups against the Firestore emulator (admin SDK).
// Run with:  npm run test:emulator
const { test, describe, before, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const PROJECT_ID = 'demo-moyo-test';
const hasEmulator = !!process.env.FIRESTORE_EMULATOR_HOST;

const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { removePostFromPostGroups } = require('../../interactions/postGroupCleanup');

let db;

async function clearFirestore() {
  const host = process.env.FIRESTORE_EMULATOR_HOST;
  await fetch(`http://${host}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`, { method: 'DELETE' });
}

describe('post group cleanup on post delete (Firestore emulator)', { skip: !hasEmulator && 'FIRESTORE_EMULATOR_HOST not set' }, () => {
  before(() => {
    if (!getApps().length) initializeApp({ projectId: PROJECT_ID });
    db = getFirestore();
  });
  beforeEach(clearFirestore);

  test('removes the id from postIds and postAddedAt of every group, keeping the rest', async () => {
    const t = Timestamp.fromMillis(1000);
    await db.doc('postGroups/a').set({ name: 'A', postIds: ['p1', 'p2', 'p3'], postAddedAt: { p1: t, p2: t, p3: t } });
    await db.doc('postGroups/b').set({ name: 'B', postIds: ['p2'], postAddedAt: { p2: t } });
    await db.doc('postGroups/c').set({ name: 'C', postIds: ['p9'], postAddedAt: { p9: t } });
    await db.doc('postGroups/d').set({ name: 'D', postIds: ['x.y'], postAddedAt: { 'x.y': t } });

    assert.equal(await removePostFromPostGroups(db, 'p2'), 2);
    const a = (await db.doc('postGroups/a').get()).data();
    assert.deepEqual(a.postIds, ['p1', 'p3']); // order kept
    assert.deepEqual(Object.keys(a.postAddedAt).sort(), ['p1', 'p3']);
    const b = (await db.doc('postGroups/b').get()).data();
    assert.deepEqual(b.postIds, []);
    assert.deepEqual(b.postAddedAt, {});
    assert.deepEqual((await db.doc('postGroups/c').get()).data().postIds, ['p9']);

    // An id containing '.' is handled as one key, not a nested path.
    assert.equal(await removePostFromPostGroups(db, 'x.y'), 1);
    const d = (await db.doc('postGroups/d').get()).data();
    assert.deepEqual(d.postIds, []);
    assert.deepEqual(d.postAddedAt, {});

    assert.equal(await removePostFromPostGroups(db, 'nope'), 0);
  });
});
