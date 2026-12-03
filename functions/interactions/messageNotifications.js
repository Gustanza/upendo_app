const { onDocumentCreated, onDocumentDeleted } = require('firebase-functions/v2/firestore');
const { getStorage } = require('firebase-admin/storage');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { notifyRecipient, truncate } = require('./_util');

// Preview text for a message sent with attachments but no text, so the
// conversation list and push body aren't blank.
function attachmentLabel(attachments) {
  if (!Array.isArray(attachments) || attachments.length === 0) return '';
  const types = new Set(attachments.map((a) => a && a.type));
  if (types.size > 1) return '📎 Viambatisho';
  if (types.has('image')) return attachments.length > 1 ? `📷 Picha ${attachments.length}` : '📷 Picha';
  if (types.has('video')) return '🎥 Video';
  if (types.has('pdf')) return '📄 PDF';
  if (types.has('audio')) return '🎵 Sauti';
  return '📎 Kiambatisho';
}

// Messages are never updated by clients (see firestore.rules); a sender
// may delete their own, which cleanupConversationMessage below handles.
const notifyConversationMessage = onDocumentCreated(
  'conversations/{conversationId}/messages/{messageId}',
  async (event) => {
    const message = event.data?.data();
    // The local emulator also delivers deletes to this created trigger
    // (event.data has no data); nothing to notify about then.
    if (!message) return;
    const senderId = message.senderId;
    const text = message.text || attachmentLabel(message.attachments);

    const conversationRef = getFirestore().collection('conversations').doc(event.params.conversationId);
    const conversationSnap = await conversationRef.get();
    if (!conversationSnap.exists) return;

    const conversation = conversationSnap.data();
    const participants = conversation.participants || [];
    const recipientId = participants.find((uid) => uid !== senderId);

    // Keeps the conversation list's preview fields current — mirrors how
    // updateCommentCount/updateLikeCount (counters.js) maintain server-only
    // aggregate fields elsewhere; clients never write these directly (see
    // firestore.rules, which has no allow update for /conversations).
    await conversationRef.update({
      lastMessage: { text, senderId, createdAt: message.createdAt },
      updatedAt: FieldValue.serverTimestamp(),
    });

    const senderName = (conversation.participantNames || {})[senderId] || 'Mtumiaji';

    await notifyRecipient({
      recipientId,
      actorId: senderId,
      title: senderName,
      body: truncate(text),
      type: 'message',
      conversationId: event.params.conversationId,
    });
  },
);

// Preview fields for the newest message still in the conversation, or
// null when none is left.
async function latestMessagePreview(conversationRef) {
  const snap = await conversationRef.collection('messages')
    .orderBy('createdAt', 'desc').limit(1).get();
  if (snap.empty) return null;
  const m = snap.docs[0].data();
  return {
    text: m.text || attachmentLabel(m.attachments),
    senderId: m.senderId,
    createdAt: m.createdAt,
  };
}

// A sender deleted their message (firestore.rules allows only that):
// remove its poll answers and Storage files, and if it was the one shown
// in the conversation list, show the newest remaining message instead.
// updatedAt is left alone so the conversation keeps its place in the list.
const cleanupConversationMessage = onDocumentDeleted(
  'conversations/{conversationId}/messages/{messageId}',
  async (event) => {
    const { conversationId, messageId } = event.params;
    const db = getFirestore();
    await db.recursiveDelete(event.data.ref);
    await getStorage().bucket()
      .deleteFiles({ prefix: `conversations/${conversationId}/${messageId}/`, force: true })
      .catch((err) => console.error(`cleanupConversationMessage: files of ${messageId}`, err));

    const conversationRef = db.collection('conversations').doc(conversationId);
    const conversationSnap = await conversationRef.get();
    if (!conversationSnap.exists) return;
    const shown = conversationSnap.data().lastMessage;
    const deleted = event.data.data();
    const wasShown = shown
      && shown.senderId === deleted.senderId
      && shown.createdAt && deleted.createdAt
      && shown.createdAt.isEqual(deleted.createdAt);
    if (!wasShown) return;
    await conversationRef.update({ lastMessage: await latestMessagePreview(conversationRef) });
  },
);

module.exports = { notifyConversationMessage, cleanupConversationMessage, latestMessagePreview };
