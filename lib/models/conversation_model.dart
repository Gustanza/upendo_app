import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/chat_visibility.dart';

class ConversationModel {
  final String id;
  final List<String> participants;
  final Map<String, String> participantNames;
  final String? lastMessageText;
  final String? lastMessageSenderId;
  // When the message shown as lastMessage was sent (lastMessage.createdAt,
  // written by notifyConversationMessage). Older docs may lack it; the
  // unread check then falls back to updatedAt.
  final DateTime? lastMessageCreatedAt;
  final DateTime? updatedAt;
  // "Delete chat (for me)": uid → when that participant deleted the chat.
  // Only the deleting participant's view changes — see chat_visibility.dart.
  // Absent on conversations nobody has deleted (every pre-existing doc).
  final Map<String, DateTime> deletedAt;
  // Inbox read marker: uid → when that participant last had the chat open
  // (ConversationService.markRead). Missing for anyone who hasn't opened it
  // since this field was introduced — see isConversationUnread.
  final Map<String, DateTime> lastReadAt;
  // Inbox archive: uid → when that participant archived the chat. The key
  // is removed on unarchive, so presence alone means "archived".
  final Map<String, DateTime> archivedAt;

  ConversationModel({
    required this.id,
    required this.participants,
    required this.participantNames,
    this.lastMessageText,
    this.lastMessageSenderId,
    this.lastMessageCreatedAt,
    this.updatedAt,
    this.deletedAt = const {},
    this.lastReadAt = const {},
    this.archivedAt = const {},
  });

  factory ConversationModel.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? const {};
    final lastMessage = data['lastMessage'] is Map
        ? Map<String, dynamic>.from(data['lastMessage'] as Map)
        : null;
    final lastMessageCreatedAt = lastMessage?['createdAt'];
    return ConversationModel(
      id: doc.id,
      participants: List<String>.from(data['participants'] ?? const []),
      participantNames:
          Map<String, String>.from(data['participantNames'] ?? const {}),
      lastMessageText: lastMessage?['text'] as String?,
      lastMessageSenderId: lastMessage?['senderId'] as String?,
      lastMessageCreatedAt: lastMessageCreatedAt is Timestamp
          ? lastMessageCreatedAt.toDate()
          : null,
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
      deletedAt: parseTimestampMap(data['deletedAt']),
      lastReadAt: parseTimestampMap(data['lastReadAt']),
      archivedAt: parseTimestampMap(data['archivedAt']),
    );
  }

  /// Parses a per-user `{uid: Timestamp}` map (deletedAt, lastReadAt,
  /// archivedAt). A value still pending its FieldValue.serverTimestamp()
  /// (null in the local cache right after this device wrote it) counts as
  /// "now", so the effect (chat hidden, read, archived) shows immediately
  /// instead of after the server round-trip.
  static Map<String, DateTime> parseTimestampMap(dynamic raw, {DateTime? now}) {
    if (raw is! Map) return const {};
    final result = <String, DateTime>{};
    raw.forEach((key, value) {
      if (value is Timestamp) {
        result['$key'] = value.toDate();
      } else if (value == null) {
        result['$key'] = now ?? DateTime.now();
      }
    });
    return result;
  }

  /// Kept for existing callers/tests — same as [parseTimestampMap].
  static Map<String, DateTime> parseDeletedAt(dynamic raw, {DateTime? now}) =>
      parseTimestampMap(raw, now: now);

  String otherParticipantId(String myUid) =>
      participants.firstWhere((p) => p != myUid, orElse: () => '');

  String otherParticipantName(String myUid, {String fallback = ''}) =>
      participantNames[otherParticipantId(myUid)] ?? fallback;

  DateTime? deletedAtFor(String uid) => deletedAt[uid];

  bool isVisibleTo(String uid) => isConversationVisible(
        deletedAt: deletedAt[uid],
        updatedAt: updatedAt,
      );

  /// The newest message came from the other person after [uid] last had
  /// the chat open.
  bool isUnreadFor(String uid) => isConversationUnread(
        myUid: uid,
        lastSenderId: lastMessageSenderId,
        lastMessageAt: lastMessageCreatedAt ?? updatedAt,
        lastReadAt: lastReadAt[uid],
      );

  bool isArchivedFor(String uid) => archivedAt.containsKey(uid);
}
