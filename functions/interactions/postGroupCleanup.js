const { onDocumentDeleted } = require('firebase-functions/v2/firestore');
const { getFirestore, FieldValue, FieldPath } = require('firebase-admin/firestore');

// Post groups ("Topic Collections", postGroups/{id}) list posts by id in
// postIds, with postAddedAt.{postId} = when each was added. When an admin
// deletes a post, it's removed from every group that lists it, so the
// app's "N topics" count and "new in this group" badge don't keep counting
// a post nobody can open (the group screen already skips missing posts).

async function removePostFromPostGroups(db, postId) {
  const snap = await db.collection('postGroups').where('postIds', 'array-contains', postId).get();
  // FieldPath, not a dotted string: a document id may itself contain '.'.
  await Promise.all(snap.docs.map((d) => d.ref.update(
    new FieldPath('postIds'), FieldValue.arrayRemove(postId),
    new FieldPath('postAddedAt', postId), FieldValue.delete(),
  )));
  return snap.size;
}

const removeDeletedPostFromPostGroups = onDocumentDeleted('posts/{postId}', async (event) => {
  await removePostFromPostGroups(getFirestore(), event.params.postId);
});

module.exports = { removePostFromPostGroups, removeDeletedPostFromPostGroups };
