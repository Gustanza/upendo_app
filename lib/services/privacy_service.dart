import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Someone the signed-in user blocked — users/{me}/blocked/{uid}.
class BlockedUser {
  final String uid;
  final String name;
  final DateTime? blockedAt;

  const BlockedUser({required this.uid, required this.name, this.blockedAt});

  factory BlockedUser.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    final at = data['blockedAt'];
    return BlockedUser(
      uid: doc.id,
      name: (data['name'] as String?) ?? '',
      // Pending server timestamp (just blocked on this device) → now.
      blockedAt: at is Timestamp ? at.toDate() : DateTime.now(),
    );
  }
}

/// Inbox privacy: who may start chats with me (users/{me}.allowNewChats)
/// and whom I blocked (users/{me}/blocked/{uid}). Both are enforced by
/// firestore.rules on conversation and message creation — this class only
/// reads and writes the settings.
class PrivacyService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  CollectionReference<Map<String, dynamic>> _blocked(String uid) =>
      _db.collection('users').doc(uid).collection('blocked');

  /// users/{me}.allowNewChats — true when missing (the default).
  Stream<bool> watchAllowNewChats() {
    final uid = _uid;
    if (uid == null) return Stream.value(true);
    return _db
        .collection('users')
        .doc(uid)
        .snapshots()
        .map((s) => s.data()?['allowNewChats'] != false);
  }

  /// update(), not set(): the profile doc always exists by the time the
  /// inbox is reachable, and a set() could create a partial user doc.
  Future<void> setAllowNewChats(bool allow) {
    final uid = _uid!;
    return _db.collection('users').doc(uid).update({'allowNewChats': allow});
  }

  /// Everyone I blocked, most recent first.
  Stream<List<BlockedUser>> watchBlocked() {
    final uid = _uid;
    if (uid == null) return Stream.value(const []);
    return _blocked(uid).snapshots().map((snap) {
      final list = snap.docs.map(BlockedUser.fromFirestore).toList()
        ..sort((a, b) => (b.blockedAt ?? DateTime(0)).compareTo(a.blockedAt ?? DateTime(0)));
      return list;
    });
  }

  /// Just the blocked uids — one listener for a whole list screen.
  Stream<Set<String>> watchBlockedIds() =>
      watchBlocked().map((list) => list.map((b) => b.uid).toSet());

  /// Whether I blocked [otherUid].
  Stream<bool> watchIsBlocked(String otherUid) {
    final uid = _uid;
    if (uid == null || otherUid.isEmpty) return Stream.value(false);
    return _blocked(uid).doc(otherUid).snapshots().map((s) => s.exists);
  }

  /// Blocks [otherUid]. Their existing conversation and its history stay;
  /// firestore.rules then refuses their new messages and new conversations.
  Future<void> block(String otherUid, String name) {
    final uid = _uid!;
    final trimmed = name.trim();
    return _blocked(uid).doc(otherUid).set({
      // Shown in Blocked users; capped like firestore.rules (≤ 200 chars).
      'name': trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed,
      'blockedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unblock(String otherUid) =>
      _blocked(_uid!).doc(otherUid).delete();
}
