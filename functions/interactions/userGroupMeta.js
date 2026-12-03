const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { isAdminAuth } = require('../admin/isAdmin');

// Backfill for the server-only user group fields the app's unread badges
// need (see scopedFeeds.js, which keeps them up to date from now on):
//   memberUids     — uids of userGroups/{g}/members/*
//   lastActivityAt — createdAt of the newest post or chat message
// Groups created before those triggers existed have neither. The admin
// dashboard (UserGroupsView) calls this when opened; it's idempotent, only
// writes groups whose fields are missing or out of date, and after one
// clean run only reads a marker doc (see runBackfillOnce).

function millisOf(ts) {
  return ts && typeof ts.toMillis === 'function' ? ts.toMillis() : null;
}

// The later of two Firestore Timestamps (either may be null/undefined).
function latestTimestamp(a, b) {
  const ma = millisOf(a);
  const mb = millisOf(b);
  if (ma === null) return mb === null ? null : b;
  if (mb === null) return a;
  return mb > ma ? b : a;
}

function sameMembers(current, wanted) {
  if (!Array.isArray(current)) return false;
  const a = new Set(current);
  return a.size === wanted.length && wanted.every((uid) => a.has(uid));
}

// Pure: the update a group doc needs, or null when it's already right.
//  * memberUids is replaced by the exact (deduplicated, sorted) member list
//    when it differs as a set — order is irrelevant to array-contains.
//  * lastActivityAt only ever moves forward: an existing newer value (set
//    by the trigger) is kept.
function userGroupMetaPatch(existing, memberUids, latestActivity) {
  const data = existing || {};
  const wanted = [...new Set(memberUids.filter((u) => typeof u === 'string' && u))].sort();
  const patch = {};
  if (!sameMembers(data.memberUids, wanted)) patch.memberUids = wanted;
  const current = millisOf(data.lastActivityAt);
  const latest = millisOf(latestActivity);
  if (latest !== null && (current === null || latest > current)) {
    patch.lastActivityAt = latestActivity;
  }
  return Object.keys(patch).length ? patch : null;
}

async function newestCreatedAt(tx, collectionRef) {
  const snap = await tx.get(collectionRef.orderBy('createdAt', 'desc').limit(1));
  return snap.empty ? null : snap.docs[0].get('createdAt') || null;
}

// One transaction per group, so a member joining/leaving (and its trigger
// updating the group doc) while this runs makes it retry with fresh data
// instead of overwriting memberUids with a stale list.
async function backfillGroup(db, groupRef) {
  return db.runTransaction(async (tx) => {
    const groupSnap = await tx.get(groupRef);
    if (!groupSnap.exists) return false;
    const members = await tx.get(groupRef.collection('members').select());
    const newest = latestTimestamp(
      await newestCreatedAt(tx, groupRef.collection('posts')),
      await newestCreatedAt(tx, groupRef.collection('messages')),
    );
    const patch = userGroupMetaPatch(groupSnap.data(), members.docs.map((d) => d.id), newest);
    if (!patch) return false;
    tx.update(groupRef, patch);
    return true;
  });
}

const CONCURRENCY = 10;

async function backfillUserGroupMetaFor(db) {
  const groups = await db.collection('userGroups').select().get();
  let updated = 0;
  let failed = 0;
  const refs = groups.docs.map((d) => d.ref);
  for (let i = 0; i < refs.length; i += CONCURRENCY) {
    const results = await Promise.allSettled(refs.slice(i, i + CONCURRENCY).map((ref) => backfillGroup(db, ref)));
    for (const [k, r] of results.entries()) {
      if (r.status === 'fulfilled') {
        if (r.value) updated++;
      } else {
        failed++;
        console.error(`backfillUserGroupMeta: ${refs[i + k].path} failed`, r.reason);
      }
    }
  }
  return { scanned: refs.length, updated, failed };
}

// Once a run has completed without failures, the triggers keep every
// group current, so later calls (the dashboard calls this on every load)
// return straight away after reading this one marker doc instead of
// re-reading every group's members. `{ force: true }` runs it anyway.
// Bump BACKFILL_VERSION to make it run again after changing what it fills.
const BACKFILL_VERSION = 1;
const MARKER_PATH = 'adminMeta/userGroupBackfill';

async function runBackfillOnce(db, { force = false } = {}) {
  const marker = db.doc(MARKER_PATH);
  if (!force) {
    const snap = await marker.get();
    if (snap.exists && snap.get('version') >= BACKFILL_VERSION) {
      return { skipped: true, scanned: 0, updated: 0, failed: 0 };
    }
  }
  const result = await backfillUserGroupMetaFor(db);
  if (result.failed === 0) {
    await marker.set({ version: BACKFILL_VERSION, doneAt: FieldValue.serverTimestamp(), ...result });
  }
  return { skipped: false, ...result };
}

const backfillUserGroupMeta = onCall(async (request) => {
  const db = getFirestore();
  if (!(await isAdminAuth(request.auth, db))) {
    throw new HttpsError('permission-denied', 'Admins only');
  }
  return runBackfillOnce(db, { force: request.data?.force === true });
});

module.exports = {
  latestTimestamp,
  userGroupMetaPatch,
  backfillUserGroupMetaFor,
  runBackfillOnce,
  backfillUserGroupMeta,
  MARKER_PATH,
};
