// Inbox (conversation list) rules — pure functions shared by
// ConversationsScreen, InboxContactsScreen, ConversationScreen's in-chat
// search, the Home header badge and the unit tests
// (test/inbox_filters_test.dart).

import '../models/conversation_model.dart';

/// The filter chips above the conversation list.
enum InboxFilter { all, unread, archived }

// ── Search normalization ─────────────────────────────────────────────────

// Accented Latin letters (French names/messages, the odd Swahili loanword)
// folded to their base letter. Every entry maps ONE UTF-16 code unit to ONE
// code unit, so a normalized string has the same length as the original and
// a match found in it can be highlighted at the same offsets in the
// original text (see searchMatchRanges).
const Map<String, String> _foldMap = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'æ': 'a',
  'ç': 'c', 'č': 'c', 'ć': 'c',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'ı': 'i',
  'ñ': 'n', 'ń': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o', 'œ': 'o',
  'ß': 's', 'š': 's', 'ś': 's',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u',
  'ý': 'y', 'ÿ': 'y',
  'ž': 'z', 'ź': 'z', 'ż': 'z',
};

/// Lower-cases [input] and strips common diacritics ("Émile" → "emile"),
/// keeping the length unchanged: characters whose lower-case form isn't a
/// single code unit (e.g. 'İ') are kept as they are.
String normalizeForSearch(String input) {
  final out = StringBuffer();
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    var lower = ch.toLowerCase();
    if (lower.length != 1) lower = ch;
    out.write(_foldMap[lower] ?? lower);
  }
  return out.toString();
}

/// Whether [text] contains [query], ignoring case and diacritics. A blank
/// query matches everything.
bool searchMatches(String? text, String query) {
  final q = normalizeForSearch(query.trim());
  if (q.isEmpty) return true;
  if (text == null || text.isEmpty) return false;
  return normalizeForSearch(text).contains(q);
}

/// Non-overlapping [start, end) ranges of [query] inside [text], ignoring
/// case and diacritics — used to highlight in-chat search hits. Offsets
/// refer to the original [text] (normalization keeps the length).
List<(int, int)> searchMatchRanges(String text, String query) {
  final q = normalizeForSearch(query.trim());
  if (q.isEmpty || text.isEmpty) return const [];
  final haystack = normalizeForSearch(text);
  final ranges = <(int, int)>[];
  var from = 0;
  while (true) {
    final at = haystack.indexOf(q, from);
    if (at < 0) break;
    ranges.add((at, at + q.length));
    from = at + q.length;
  }
  return ranges;
}

// ── Conversation list ────────────────────────────────────────────────────

/// The conversations shown under [filter], narrowed by [query] (matched
/// against the other person's display name and the last message text).
/// [nameOf] returns the display name used in the row so search matches
/// what the user sees (including the localized "User" fallback).
///
/// Archived chats appear only under [InboxFilter.archived] — a new message
/// doesn't unarchive (WhatsApp behaviour). Input order is kept (the list
/// arrives newest-first from Firestore).
List<ConversationModel> filterInbox(
  List<ConversationModel> conversations, {
  required String myUid,
  required InboxFilter filter,
  String query = '',
  required String Function(ConversationModel c) nameOf,
}) {
  return conversations.where((c) {
    final archived = c.isArchivedFor(myUid);
    switch (filter) {
      case InboxFilter.all:
        if (archived) return false;
      case InboxFilter.unread:
        if (archived || !c.isUnreadFor(myUid)) return false;
      case InboxFilter.archived:
        if (!archived) return false;
    }
    if (query.trim().isEmpty) return true;
    return searchMatches(nameOf(c), query) ||
        searchMatches(c.lastMessageText, query);
  }).toList();
}

/// Numbers for the chips and the Home header badge.
class InboxCounts {
  /// Unread chats that are not archived — the "Unread" chip and the Home
  /// inbox badge.
  final int unread;

  /// All archived chats — the "Archived" chip.
  final int archived;

  /// Archived chats with unread messages — shown as a badge on the
  /// "Archived" chip so they're not silently lost.
  final int archivedUnread;

  const InboxCounts({
    required this.unread,
    required this.archived,
    required this.archivedUnread,
  });
}

InboxCounts countInbox(List<ConversationModel> conversations, String myUid) {
  var unread = 0, archived = 0, archivedUnread = 0;
  for (final c in conversations) {
    final isUnread = c.isUnreadFor(myUid);
    if (c.isArchivedFor(myUid)) {
      archived++;
      if (isUnread) archivedUnread++;
    } else if (isUnread) {
      unread++;
    }
  }
  return InboxCounts(
    unread: unread,
    archived: archived,
    archivedUnread: archivedUnread,
  );
}

/// Text for a numeric badge: "1" … "99", then "99+".
String badgeLabel(int count) => count > 99 ? '99+' : '$count';

// ── Contacts ─────────────────────────────────────────────────────────────

/// Someone the user has a conversation with.
class InboxContact {
  final String uid;
  final String name;
  final String conversationId;

  const InboxContact({
    required this.uid,
    required this.name,
    required this.conversationId,
  });
}

/// One entry per other participant across [conversations] (archived ones
/// included), sorted by name (case/diacritic-insensitive, uid as the
/// tie-break so the order is stable). If malformed data ever yields two
/// conversations with the same person, the first one (= most recent, as
/// the list arrives newest-first) wins, but a non-blank stored name from a
/// later one is used if the first has none. [displayNameOf] turns a stored
/// name into what's shown (e.g. blank → localized "User").
List<InboxContact> contactsFrom(
  List<ConversationModel> conversations, {
  required String myUid,
  required String Function(String? storedName) displayNameOf,
}) {
  final byUid = <String, InboxContact>{};
  final storedNames = <String, String>{};
  for (final c in conversations) {
    final other = c.otherParticipantId(myUid);
    if (other.isEmpty || other == myUid) continue;
    final stored = c.participantNames[other]?.trim() ?? '';
    if ((storedNames[other] ?? '').isEmpty && stored.isNotEmpty) {
      storedNames[other] = stored;
    }
    byUid.putIfAbsent(
      other,
      () => InboxContact(uid: other, name: '', conversationId: c.id),
    );
  }
  final contacts = byUid.values
      .map((e) => InboxContact(
            uid: e.uid,
            name: displayNameOf(storedNames[e.uid]),
            conversationId: e.conversationId,
          ))
      .toList()
    ..sort((a, b) {
      final byName =
          normalizeForSearch(a.name).compareTo(normalizeForSearch(b.name));
      return byName != 0 ? byName : a.uid.compareTo(b.uid);
    });
  return contacts;
}

/// Contacts whose name contains [query] (case/diacritic-insensitive).
List<InboxContact> filterContacts(List<InboxContact> contacts, String query) =>
    query.trim().isEmpty
        ? contacts
        : contacts.where((c) => searchMatches(c.name, query)).toList();
