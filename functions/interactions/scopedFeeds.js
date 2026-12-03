const { onDocumentWritten, onDocumentDeleted, onDocumentCreated } = require('firebase-functions/v2/firestore');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getStorage } = require('firebase-admin/storage');
const { transitionDelta } = require('./_util');

// Server-side upkeep for the feeds added alongside the community wall:
//  * subcategoryFeeds/{categoryId}/posts|messages — every subcategory's
//    open discussion feed and chat room,
//  * userGroups/{groupId}/posts|messages|members — user groups.
// Same jobs counters.js/cleanupThreadPost.js do for /threadPosts:
// likeCount/commentCount/memberCount are server-only fields, and deleting
// a post/message/group removes its subcollections and Storage files.
// User groups also get two server-only fields for the app's unread badges
// (UnreadBadgeService): memberUids (who's a member — the app has no other
// way to query "groups I'm in") and lastActivityAt (newest post/message).
// Existing groups are backfilled by backfillUserGroupMeta (userGroupMeta.js).
// No push notifications here on purpose — broadcasting every subcategory
// or group post to all users (like the wall does) would be far too noisy.

// The doc that owns the subcollection a trigger fired in
// (…/posts/{postId}/replies/{id} → …/posts/{postId}).
function parentDocRef(event) {
  const snap = event.data.after.exists ? event.data.after : event.data.before;
  return snap.ref.parent.parent;
}

// The parent may already be gone (e.g. its replies being deleted by the
// cleanup below) — update() then fails with NOT_FOUND, which is expected
// and must not recreate the doc (so no set/merge here).
async function updateIfExists(ref, data) {
  try {
    await ref.update(data);
  } catch (err) {
    if (err && err.code === 5) return; // NOT_FOUND
    throw err;
  }
}

function bump(ref, field, delta) {
  return updateIfExists(ref, { [field]: FieldValue.increment(delta) });
}

function counter(path, field) {
  return onDocumentWritten(path, async (event) => {
    const delta = transitionDelta(event);
    if (delta === 0) return;
    await bump(parentDocRef(event), field, delta);
  });
}

const updateSubcategoryReplyCount = counter('subcategoryFeeds/{categoryId}/posts/{postId}/replies/{replyId}', 'commentCount');
const updateSubcategoryLikeCount = counter('subcategoryFeeds/{categoryId}/posts/{postId}/likes/{uid}', 'likeCount');
const updateGroupReplyCount = counter('userGroups/{groupId}/posts/{postId}/replies/{replyId}', 'commentCount');
const updateGroupLikeCount = counter('userGroups/{groupId}/posts/{postId}/likes/{uid}', 'likeCount');

// Member joins/leaves: memberCount ± 1, and memberUids brought in line with
// whether members/{uid} exists NOW (read in the same transaction). Firestore
// trigger events aren't delivered in order, so applying arrayUnion/
// arrayRemove from the event alone could, for a quick join → leave →
// rejoin, end with memberUids disagreeing with the members subcollection;
// deciding from the current doc converges whatever the delivery order.
// (memberCount may still drift on a retried event, exactly as before; the
// backfill doesn't touch it.)
const updateGroupMemberCount = onDocumentWritten('userGroups/{groupId}/members/{uid}', async (event) => {
  const delta = transitionDelta(event);
  if (delta === 0) return;
  const groupRef = parentDocRef(event);
  const memberRef = groupRef.collection('members').doc(event.params.uid);
  await getFirestore().runTransaction(async (tx) => {
    const [groupSnap, memberSnap] = await Promise.all([tx.get(groupRef), tx.get(memberRef)]);
    // Group already deleted: don't recreate it.
    if (!groupSnap.exists) return;
    tx.update(groupRef, memberChangePatch(event.params.uid, delta, memberSnap.exists));
  });
});

// memberCount follows the event; memberUids follows the member doc's
// current existence (see above).
function memberChangePatch(uid, delta, isMemberNow) {
  return {
    memberCount: FieldValue.increment(delta),
    memberUids: isMemberNow ? FieldValue.arrayUnion(uid) : FieldValue.arrayRemove(uid),
  };
}

// A new post or chat message bumps the group's lastActivityAt. The trigger
// time (>= the item's createdAt) is used rather than the item's own
// createdAt, so out-of-order deliveries can never move it backwards past
// an item the app hasn't counted yet.
function touchGroupActivity(path) {
  return onDocumentCreated(path, async (event) => {
    await updateIfExists(
      event.data.ref.parent.parent,
      { lastActivityAt: FieldValue.serverTimestamp() },
    );
  });
}

const touchGroupActivityOnPost = touchGroupActivity('userGroups/{groupId}/posts/{postId}');
const touchGroupActivityOnMessage = touchGroupActivity('userGroups/{groupId}/messages/{messageId}');

async function deleteStorageFolder(prefix) {
  await getStorage().bucket().deleteFiles({ prefix, force: true })
    .catch((err) => console.error(`scopedFeeds: failed to delete ${prefix}`, err));
}

// recursiveDelete on an already-deleted doc removes whatever
// subcollections (replies/likes/pollResponses) it left behind, in batches.
function cleanupOnDelete(path) {
  return onDocumentDeleted(path, async (event) => {
    const ref = event.data.ref;
    await getFirestore().recursiveDelete(ref);
    await deleteStorageFolder(`${ref.path}/`);
  });
}

const cleanupSubcategoryPost = cleanupOnDelete('subcategoryFeeds/{categoryId}/posts/{postId}');
const cleanupGroupPost = cleanupOnDelete('userGroups/{groupId}/posts/{postId}');
const cleanupSubcategoryMessage = cleanupOnDelete('subcategoryFeeds/{categoryId}/messages/{messageId}');
const cleanupGroupMessage = cleanupOnDelete('userGroups/{groupId}/messages/{messageId}');

// Deleting a group (by its owner in the app, or an admin from the
// dashboard) removes its members, bans, posts (with replies/likes/polls),
// chat and every uploaded file, including the profile picture.
const cleanupUserGroup = cleanupOnDelete('userGroups/{groupId}');

module.exports = {
  updateSubcategoryReplyCount,
  updateSubcategoryLikeCount,
  updateGroupReplyCount,
  updateGroupLikeCount,
  updateGroupMemberCount,
  touchGroupActivityOnPost,
  touchGroupActivityOnMessage,
  memberChangePatch,
  cleanupSubcategoryPost,
  cleanupGroupPost,
  cleanupSubcategoryMessage,
  cleanupGroupMessage,
  cleanupUserGroup,
};
