import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/models/conversation_model.dart';
import 'package:upendo_app/utils/chat_visibility.dart';
import 'package:upendo_app/utils/inbox_filters.dart';

// Inbox upgrade: unread (per-user read marker), archive filtering, search
// normalization and contacts — the pure rules behind ConversationsScreen,
// InboxContactsScreen, in-chat search and the Home header badge.
void main() {
  final t0 = DateTime(2026, 12, 2, 10); // after inboxReadMarkersSince
  DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

  ConversationModel conv(
    String id, {
    String other = 'bob',
    String otherName = 'Bob',
    String? lastSender,
    String? lastText,
    DateTime? lastAt,
    DateTime? updatedAt,
    Map<String, DateTime> lastReadAt = const {},
    Map<String, DateTime> archivedAt = const {},
    Map<String, DateTime> deletedAt = const {},
  }) =>
      ConversationModel(
        id: id,
        participants: ['me', other]..sort(),
        participantNames: {'me': 'Me', other: otherName},
        lastMessageSenderId: lastSender,
        lastMessageText: lastText,
        lastMessageCreatedAt: lastAt,
        updatedAt: updatedAt ?? lastAt,
        lastReadAt: lastReadAt,
        archivedAt: archivedAt,
        deletedAt: deletedAt,
      );

  group('isConversationUnread', () {
    test('missing lastReadAt: unread only if the other person wrote last', () {
      expect(isConversationUnread(myUid: 'me', lastSenderId: 'bob', lastMessageAt: at(1)), isTrue);
      // Chats whose last message predates read markers don't flood the badge.
      expect(
          isConversationUnread(
              myUid: 'me', lastSenderId: 'bob', lastMessageAt: DateTime.utc(2026, 11, 30)),
          isFalse);
      // Pending server timestamp on a fresh message from the other person.
      expect(isConversationUnread(myUid: 'me', lastSenderId: 'bob'), isTrue);
      expect(isConversationUnread(myUid: 'me', lastSenderId: 'me', lastMessageAt: at(1)), isFalse);
      // A brand-new chat with no messages yet.
      expect(isConversationUnread(myUid: 'me'), isFalse);
      expect(isConversationUnread(myUid: 'me', lastSenderId: ''), isFalse);
    });

    test('my own last message is never unread, whatever the marker', () {
      expect(
        isConversationUnread(myUid: 'me', lastSenderId: 'me', lastMessageAt: at(5), lastReadAt: at(1)),
        isFalse,
      );
    });

    test("compares the other person's last message with my read marker", () {
      expect(
        isConversationUnread(myUid: 'me', lastSenderId: 'bob', lastMessageAt: at(5), lastReadAt: at(1)),
        isTrue,
      );
      expect(
        isConversationUnread(myUid: 'me', lastSenderId: 'bob', lastMessageAt: at(1), lastReadAt: at(5)),
        isFalse,
      );
      // Same instant: read (the marker is stamped after the message landed).
      expect(
        isConversationUnread(myUid: 'me', lastSenderId: 'bob', lastMessageAt: at(1), lastReadAt: at(1)),
        isFalse,
      );
    });

    test('unknown message time with a known marker counts as read', () {
      expect(
        isConversationUnread(myUid: 'me', lastSenderId: 'bob', lastMessageAt: null, lastReadAt: at(1)),
        isFalse,
      );
    });

    test('a pending (null) lastReadAt server timestamp is parsed as now → read', () {
      final now = at(60);
      final parsed = ConversationModel.parseTimestampMap({'me': null}, now: now);
      expect(parsed['me'], now);
      final c = conv('a', lastSender: 'bob', lastAt: at(59), lastReadAt: parsed);
      expect(c.isUnreadFor('me'), isFalse);
    });

    test('ConversationModel falls back to updatedAt when lastMessage has no createdAt', () {
      final c = ConversationModel(
        id: 'x',
        participants: const ['bob', 'me'],
        participantNames: const {},
        lastMessageSenderId: 'bob',
        updatedAt: at(10),
        lastReadAt: {'me': at(5)},
      );
      expect(c.isUnreadFor('me'), isTrue);
      // The read marker is per user: Bob's view is unaffected by mine.
      expect(c.isUnreadFor('bob'), isFalse);
    });
  });

  group('parseTimestampMap', () {
    test('reads Timestamps, pending → now, ignores junk and non-maps', () {
      final now = at(99);
      final parsed = ConversationModel.parseTimestampMap({
        'a': Timestamp.fromDate(at(1)),
        'b': null,
        'c': 42,
      }, now: now);
      expect(parsed, {'a': at(1), 'b': now});
      expect(ConversationModel.parseTimestampMap(null), isEmpty);
      expect(ConversationModel.parseTimestampMap('x'), isEmpty);
    });
  });

  group('filterInbox / countInbox', () {
    final readChat = conv('read', other: 'ann', otherName: 'Ann', lastSender: 'ann',
        lastText: 'Habari', lastAt: at(1), lastReadAt: {'me': at(2)});
    final unreadChat = conv('unread', other: 'bob', otherName: 'Bob', lastSender: 'bob',
        lastText: 'Uko wapi?', lastAt: at(3));
    final archivedRead = conv('arch-read', other: 'cat', otherName: 'Cat', lastSender: 'me',
        lastText: 'ok', lastAt: at(4), archivedAt: {'me': at(5)});
    // A new message after archiving does NOT unarchive it.
    final archivedUnread = conv('arch-unread', other: 'dan', otherName: 'Dan', lastSender: 'dan',
        lastText: 'new!', lastAt: at(9), archivedAt: {'me': at(5)}, lastReadAt: {'me': at(4)});
    // Archived by the OTHER participant only — still in my inbox.
    final archivedByOther = conv('other-arch', other: 'eve', otherName: 'Eve', lastSender: 'me',
        lastText: 'bye', lastAt: at(6), archivedAt: {'eve': at(7)});
    final all = [unreadChat, readChat, archivedRead, archivedUnread, archivedByOther];
    String nameOf(ConversationModel c) => c.otherParticipantName('me');

    List<String> ids(InboxFilter f, [String q = '']) =>
        filterInbox(all, myUid: 'me', filter: f, query: q, nameOf: nameOf)
            .map((c) => c.id)
            .toList();

    test('All excludes my archived chats and keeps the input order', () {
      expect(ids(InboxFilter.all), ['unread', 'read', 'other-arch']);
    });

    test('Unread shows only unread, non-archived chats', () {
      expect(ids(InboxFilter.unread), ['unread']);
    });

    test('Archived shows my archived chats, read or not', () {
      expect(ids(InboxFilter.archived), ['arch-read', 'arch-unread']);
    });

    test('counts: unread excludes archived; archived unread counted separately', () {
      final counts = countInbox(all, 'me');
      expect(counts.unread, 1);
      expect(counts.archived, 2);
      expect(counts.archivedUnread, 1);
    });

    test('search matches the name or the last message, within the chosen filter', () {
      expect(ids(InboxFilter.all, 'bo'), ['unread']);
      expect(ids(InboxFilter.all, 'HABARI'), ['read']);
      expect(ids(InboxFilter.all, 'dan'), isEmpty); // archived
      expect(ids(InboxFilter.archived, 'dan'), ['arch-unread']);
      expect(ids(InboxFilter.all, '   '), ['unread', 'read', 'other-arch']);
      expect(ids(InboxFilter.all, 'zzz'), isEmpty);
    });

    test('search uses the displayed name (e.g. the localized fallback)', () {
      final nameless = conv('nameless', other: 'x', otherName: '', lastSender: 'me', lastAt: at(1));
      final found = filterInbox([nameless],
          myUid: 'me', filter: InboxFilter.all, query: 'user', nameOf: (_) => 'User');
      expect(found.single.id, 'nameless');
    });

    test('badgeLabel caps at 99+', () {
      expect(badgeLabel(7), '7');
      expect(badgeLabel(99), '99');
      expect(badgeLabel(100), '99+');
    });
  });

  group('search normalization', () {
    test('case- and diacritic-insensitive, length preserving', () {
      expect(normalizeForSearch('Émile Ç ÀÉÎÕÜ'), 'emile c aeiou');
      expect(normalizeForSearch('Hélène').length, 'Hélène'.length);
      expect(normalizeForSearch('cœur'), 'cour');
      // Characters whose lower-case form would change the length are kept.
      expect(normalizeForSearch('İ').length, 1);
      // Emoji (surrogate pairs) survive untouched.
      expect(normalizeForSearch('Hi 💍'), 'hi 💍');
    });

    test('searchMatches', () {
      expect(searchMatches('Rendez-vous à Genève', 'geneve'), isTrue);
      expect(searchMatches('rendez-vous a geneve', 'GENÈVE'), isTrue);
      expect(searchMatches('Habari', 'x'), isFalse);
      expect(searchMatches(null, 'x'), isFalse);
      expect(searchMatches(null, ''), isTrue);
    });

    test('searchMatchRanges finds every non-overlapping hit at original offsets', () {
      const text = 'Café, CAFE et café';
      final ranges = searchMatchRanges(text, 'cafe');
      expect(ranges, [(0, 4), (6, 10), (14, 18)]);
      expect(ranges.map((r) => text.substring(r.$1, r.$2)), ['Café', 'CAFE', 'café']);
      expect(searchMatchRanges('aaaa', 'aa'), [(0, 2), (2, 4)]);
      expect(searchMatchRanges('abc', ''), isEmpty);
      expect(searchMatchRanges('', 'a'), isEmpty);
    });
  });

  group('contacts', () {
    String display(String? stored) =>
        (stored == null || stored.trim().isEmpty) ? 'User' : stored.trim();

    test('one entry per person, sorted by name ignoring case and accents', () {
      final list = [
        conv('c1', other: 'z', otherName: 'zawadi'),
        conv('c2', other: 'e', otherName: 'Émile'),
        conv('c3', other: 'a', otherName: 'Asha'),
        conv('c4', other: 'b', otherName: 'baraka', archivedAt: {'me': at(1)}),
      ];
      final contacts = contactsFrom(list, myUid: 'me', displayNameOf: display);
      expect(contacts.map((c) => c.name), ['Asha', 'baraka', 'Émile', 'zawadi']);
      expect(contacts.firstWhere((c) => c.uid == 'b').conversationId, 'c4');
    });

    test('de-duplicates the same person, keeping the first (newest) chat', () {
      final list = [
        conv('newer', other: 'bob', otherName: ''),
        conv('older', other: 'bob', otherName: 'Bob'),
      ];
      final contacts = contactsFrom(list, myUid: 'me', displayNameOf: display);
      expect(contacts, hasLength(1));
      expect(contacts.single.conversationId, 'newer');
      // A real stored name from another conversation beats the fallback.
      expect(contacts.single.name, 'Bob');
    });

    test('skips malformed conversations without another participant', () {
      final selfOnly = ConversationModel(
        id: 'bad', participants: const ['me'], participantNames: const {});
      expect(contactsFrom([selfOnly], myUid: 'me', displayNameOf: display), isEmpty);
    });

    test('blank names fall back and same names sort stably by uid', () {
      final list = [
        conv('c1', other: 'y', otherName: ''),
        conv('c2', other: 'x', otherName: '  '),
      ];
      final contacts = contactsFrom(list, myUid: 'me', displayNameOf: display);
      expect(contacts.map((c) => c.uid), ['x', 'y']);
      expect(contacts.map((c) => c.name), ['User', 'User']);
    });

    test('filterContacts', () {
      final contacts = contactsFrom([
        conv('c1', other: 'a', otherName: 'Hélène'),
        conv('c2', other: 'b', otherName: 'Juma'),
      ], myUid: 'me', displayNameOf: display);
      expect(filterContacts(contacts, 'helene').map((c) => c.uid), ['a']);
      expect(filterContacts(contacts, ''), hasLength(2));
      expect(filterContacts(contacts, 'q'), isEmpty);
    });
  });
}
