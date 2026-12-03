// "Delete chat for me" — pure rules, shared by ConversationService and the
// unit tests (test/chat_visibility_test.dart).
//
// Deleting stamps conversations/{id}.deletedAt.{myUid} with the server time.
// Nothing is removed from Firestore and the other participant's view is
// untouched. For the deleting user:
//  * the conversation is hidden from their list until a message newer than
//    their deletedAt arrives (updatedAt is bumped server-side by
//    notifyConversationMessage on every new message), and
//  * inside the conversation, only messages newer than deletedAt are shown.

/// Whether a conversation belongs in this user's list.
bool isConversationVisible({DateTime? deletedAt, DateTime? updatedAt}) {
  if (deletedAt == null) return true;
  return updatedAt != null && updatedAt.isAfter(deletedAt);
}

/// Whether a single message should be shown to a user who deleted the chat
/// at [deletedAt]. A message still pending its server timestamp
/// (createdAt == null) was just sent, so it's always newer.
bool isMessageVisible({DateTime? createdAt, DateTime? deletedAt}) {
  if (deletedAt == null || createdAt == null) return true;
  return createdAt.isAfter(deletedAt);
}

/// Filters [items] down to those created after [deletedAt].
List<T> visibleSince<T>(
  List<T> items,
  DateTime? deletedAt,
  DateTime? Function(T item) createdAtOf,
) {
  if (deletedAt == null) return items;
  return items
      .where((m) => isMessageVisible(createdAt: createdAtOf(m), deletedAt: deletedAt))
      .toList();
}

// ── Inbox read marker ──────────────────────────────────────────────────
// Opening a conversation stamps conversations/{id}.lastReadAt.{myUid} with
// the server time (ConversationService.markRead), and again while it stays
// open whenever a newer message arrives.

/// Whether a conversation counts as unread for [myUid]: its newest message
/// ([lastSenderId], sent at [lastMessageAt]) came from the other person
/// after [lastReadAt].
///
///  * No last message, or I sent it → read (my own message can't be news).
///  * No lastReadAt (never opened since read markers were introduced, or a
///    brand-new chat) → unread if the other person wrote last.
///  * Unknown [lastMessageAt] with a known lastReadAt → read: we can't
///    prove the message is newer, and a stale "unread" dot that never
///    clears is worse than a missed one.
///
/// A lastReadAt still pending its server timestamp arrives here as "now"
/// (see ConversationModel.parseTimestampMap), so opening a chat clears its
/// unread state immediately.
/// Read markers (lastReadAt) only exist from the inbox upgrade onwards.
/// A chat with no marker counts as unread only if its last message is newer
/// than this, so existing users' inbox badge doesn't jump to every old chat
/// the day the update ships.
final DateTime inboxReadMarkersSince = DateTime.utc(2026, 12, 1);

bool isConversationUnread({
  required String myUid,
  String? lastSenderId,
  DateTime? lastMessageAt,
  DateTime? lastReadAt,
  DateTime? markersSince,
}) {
  if (lastSenderId == null || lastSenderId.isEmpty || lastSenderId == myUid) {
    return false;
  }
  if (lastReadAt == null) {
    // A just-sent message (pending server time) is new by definition.
    if (lastMessageAt == null) return true;
    return lastMessageAt.isAfter(markersSince ?? inboxReadMarkersSince);
  }
  if (lastMessageAt == null) return false;
  return lastMessageAt.isAfter(lastReadAt);
}
