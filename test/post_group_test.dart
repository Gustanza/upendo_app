import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/l10n/app_localizations.dart';
import 'package:upendo_app/models/post_group_model.dart';
import 'package:upendo_app/services/post_group_service.dart';
import 'package:upendo_app/utils/post_group_unread.dart';

PostGroup _g(
  String id,
  String name, {
  int? order,
  Map<String, String> i18n = const {},
  bool active = true,
}) => PostGroup(
  id: id,
  name: name,
  order: order,
  nameI18n: i18n,
  isActive: active,
);

void main() {
  group('PostGroup.fromFirestore', () {
    test('parses a full doc', () {
      final added = Timestamp.fromMillisecondsSinceEpoch(1700000000000);
      final g = PostGroup.fromFirestore('g1', {
        'name': 'Ndoa',
        'nameI18n': {'en': 'Marriage', 'fr': 'Mariage', 'de': 'Ehe'},
        'description': '  Mada za ndoa ',
        'descriptionI18n': {'en': 'Marriage topics'},
        'iconCode': 0xe87d,
        'colorHex': 0xFF8B2942,
        'coverUrl': 'https://example.com/c.png',
        'order': 20,
        'isActive': false,
        'postIds': ['p2', 'p1', 'p3'],
        'postAddedAt': {'p1': added, 'p2': added},
      });
      expect(g.id, 'g1');
      expect(g.name, 'Ndoa');
      expect(g.nameI18n, {'en': 'Marriage', 'fr': 'Mariage'});
      expect(g.description, 'Mada za ndoa');
      expect(g.descriptionI18n, {'en': 'Marriage topics'});
      expect(g.iconCode, 0xe87d);
      expect(g.icon, Icons.favorite);
      expect(g.color, const Color(0xFF8B2942));
      expect(g.coverUrl, 'https://example.com/c.png');
      expect(g.order, 20);
      expect(g.isActive, isFalse);
      expect(g.postIds, ['p2', 'p1', 'p3']);
      expect(g.postCount, 3);
      expect(g.postAddedAtMs, {'p1': 1700000000000, 'p2': 1700000000000});
    });

    test(
      'missing fields fall back to defaults (active, no order, no posts)',
      () {
        final g = PostGroup.fromFirestore('g', {});
        expect(g.name, 'Unknown');
        expect(g.nameI18n, isEmpty);
        expect(g.description, '');
        expect(g.iconCode, PostGroup.defaultIconCode);
        expect(g.colorHex, PostGroup.defaultColorHex);
        expect(g.coverUrl, isNull);
        expect(g.order, isNull);
        expect(g.isActive, isTrue);
        expect(g.postIds, isEmpty);
        expect(g.postAddedAtMs, isEmpty);
      },
    );

    test('wrong types are ignored rather than throwing', () {
      final g = PostGroup.fromFirestore('g', {
        'name': 42,
        'description': ['x'],
        'iconCode': 'book',
        'colorHex': null,
        'coverUrl': '   ',
        'order': '3',
        'isActive': 'yes',
        'postIds': 'p1',
        'postAddedAt': ['p1'],
      });
      expect(g.name, 'Unknown');
      expect(g.description, '');
      expect(g.iconCode, PostGroup.defaultIconCode);
      expect(g.coverUrl, isNull);
      expect(g.order, isNull);
      expect(g.isActive, isTrue);
      expect(g.postIds, isEmpty);
      expect(g.postAddedAtMs, isEmpty);
    });

    test('numeric fields accept doubles', () {
      final g = PostGroup.fromFirestore('g', {
        'name': 'X',
        'order': 10.0,
        'iconCode': 59493.0,
      });
      expect(g.order, 10);
      expect(g.iconCode, 59493);
    });
  });

  group('parsePostIds', () {
    test('keeps order, drops duplicates, blanks and non-strings', () {
      expect(
        PostGroup.parsePostIds(['b', 'a', 'b', '', '  ', 3, null, 'c', 'a']),
        ['b', 'a', 'c'],
      );
    });
  });

  group('parsePostAddedAt', () {
    test(
      'accepts Timestamp / DateTime / number, skips pending (null) and junk',
      () {
        final parsed = PostGroup.parsePostAddedAt({
          'p1': Timestamp.fromMillisecondsSinceEpoch(1000),
          'p2': DateTime.fromMillisecondsSinceEpoch(2000),
          'p3': 3000,
          'p4': null, // serverTimestamp() not yet resolved in a local snapshot
          'p5': 'yesterday',
          7: Timestamp.fromMillisecondsSinceEpoch(1),
        });
        expect(parsed, {'p1': 1000, 'p2': 2000, 'p3': 3000});
      },
    );
  });

  group('localization', () {
    test('name and description fall back to the base fields', () {
      final g = PostGroup.fromFirestore('g', {
        'name': 'Ndoa',
        'nameI18n': {'en': 'Marriage', 'fr': '  '},
        'description': 'Maelezo',
        'descriptionI18n': {'fr': 'Description'},
      });
      expect(g.displayNameIn('en'), 'Marriage');
      expect(g.displayNameIn('fr'), 'Ndoa');
      expect(g.displayNameIn('sw'), 'Ndoa');
      expect(g.displayDescriptionIn('fr'), 'Description');
      expect(g.displayDescriptionIn('en'), 'Maelezo');
    });

    test('no description in any language → empty', () {
      expect(
        PostGroup.fromFirestore('g', {'name': 'X'}).displayDescriptionIn('en'),
        '',
      );
    });
  });

  group('naturalCompare', () {
    int c(String a, String b) => PostGroup.naturalCompare(a, b);

    test('numbers compare by value', () {
      expect(c('2. X', '10. X'), lessThan(0));
      expect(c('14. 📱 Relationships', '4. 💍 Marriage'), greaterThan(0));
      expect(c('item9', 'item10'), lessThan(0));
    });

    test('case-insensitive', () {
      expect(c('apple', 'Banana'), lessThan(0));
      expect(c('ABC', 'abc'), 0);
    });

    test('prefix sorts first', () {
      expect(c('Topic', 'Topic 2'), lessThan(0));
      expect(c('', 'a'), lessThan(0));
    });

    test(
      'zero padding is ignored (same rule as categories); huge numbers do '
      'not overflow',
      () {
        expect(c('1', '01'), 0);
        expect(
          c('99999999999999999999999', '100000000000000000000000'),
          lessThan(0),
        );
      },
    );
  });

  group('activeSorted', () {
    test(
      'ordered first (ascending), then unordered; ties by natural localized name',
      () {
        final groups = [
          _g('a', '10. Faith'),
          _g('b', '2. Family'),
          _g('c', 'Zeta', order: 30),
          _g('d', 'Alpha', order: 10),
          _g('e', 'Beta', order: 10),
          _g('f', 'Hidden', order: 1, active: false),
        ];
        expect(PostGroup.activeSorted(groups, 'en').map((g) => g.id), [
          'd',
          'e',
          'c',
          'b',
          'a',
        ]);
      },
    );

    test('ties use the name in the requested language', () {
      final groups = [
        _g('x', 'Afya', i18n: {'en': 'Health'}),
        _g('y', 'Biashara', i18n: {'en': 'Business'}),
      ];
      expect(PostGroup.activeSorted(groups, 'sw').map((g) => g.id), ['x', 'y']);
      expect(PostGroup.activeSorted(groups, 'en').map((g) => g.id), ['y', 'x']);
    });

    test('identical names fall back to id for a stable order', () {
      final groups = [_g('2', 'Same'), _g('1', 'Same')];
      expect(PostGroup.activeSorted(groups, 'en').map((g) => g.id), ['1', '2']);
    });
  });

  group('PostGroupService helpers', () {
    test('chunkIds splits into chunks of at most n, deduplicated', () {
      final ids = [for (var i = 0; i < 65; i++) 'p$i', 'p0'];
      final chunks = PostGroupService.chunkIds(ids, 30);
      expect(chunks.map((c) => c.length), [30, 30, 5]);
      expect(chunks.expand((c) => c).toSet().length, 65);
      expect(PostGroupService.chunkIds(const [], 30), isEmpty);
    });

    test('orderByIds keeps the group order and skips deleted posts', () {
      final byId = {'a': 1, 'b': 2, 'c': 3};
      expect(PostGroupService.orderByIds(['c', 'x', 'a', 'b', 'a'], byId), [
        3,
        1,
        2,
      ]);
    });
  });

  group('post group unread', () {
    // Times: baseline 100; group last opened at 200.
    const groupSeen = 200;
    final postSeen = <String, int>{'read': 400};
    int seenOf(String id) => postSeen[id] ?? 100;

    test(
      'posts added after the group was last opened count, older ones do not',
      () {
        final ids = postGroupNewlyAdded(
          postIds: ['old', 'new1', 'new2', 'noTime'],
          postAddedAtMs: {'old': 150, 'new1': 250, 'new2': 300, 'removed': 999},
          groupSeenMs: groupSeen,
          postSeenMs: seenOf,
          creationUnread: (_) => false,
        );
        expect(ids, ['new1', 'new2']);
      },
    );

    test('a post opened elsewhere after it was added is not new', () {
      final ids = postGroupNewlyAdded(
        postIds: ['read', 'unread'],
        postAddedAtMs: {'read': 300, 'unread': 300},
        groupSeenMs: groupSeen,
        postSeenMs: seenOf,
        creationUnread: (_) => false,
      );
      expect(ids, ['unread']);
    });

    test(
      'a brand-new (unread) post added to the group counts once, not twice',
      () {
        final total = countPostGroupUnread(
          postIds: ['fresh', 'p2'],
          postAddedAtMs: {'fresh': 300, 'p2': 300},
          groupSeenMs: groupSeen,
          postCount: (id) => id == 'fresh' ? 1 : 0, // its creation
          postSeenMs: seenOf,
          creationUnread: (id) => id == 'fresh',
        );
        expect(total, 2); // fresh: creation only; p2: added
      },
    );

    test('total = activity on its posts + newly added posts', () {
      final total = countPostGroupUnread(
        postIds: ['a', 'b', 'c'],
        postAddedAtMs: {'a': 50, 'b': 250},
        groupSeenMs: groupSeen,
        postCount: (id) => {'a': 3, 'c': 2}[id] ?? 0,
        postSeenMs: seenOf,
        creationUnread: (_) => false,
      );
      expect(total, 3 + 2 + 1);
    });

    test('empty group → 0', () {
      expect(
        countPostGroupUnread(
          postIds: const [],
          postAddedAtMs: const {'x': 999},
          groupSeenMs: 0,
          postCount: (_) => 5,
          postSeenMs: (_) => 0,
          creationUnread: (_) => false,
        ),
        0,
      );
    });
  });

  group('strings', () {
    test('section title and topic counts in sw / en / fr', () {
      final sw = lookupAppLocalizations(const Locale('sw'));
      final en = lookupAppLocalizations(const Locale('en'));
      final fr = lookupAppLocalizations(const Locale('fr'));
      expect(sw.postGroupsTitle, 'Makundi ya Mada');
      expect(en.postGroupsTitle, 'Topic Collections');
      expect(fr.postGroupsTitle, 'Collections de sujets');
      expect(sw.postGroupTopicsCount(3), 'Mada 3');
      expect(en.postGroupTopicsCount(1), '1 topic');
      expect(en.postGroupTopicsCount(4), '4 topics');
      expect(fr.postGroupTopicsCount(0), '0 sujet');
      expect(fr.postGroupTopicsCount(2), '2 sujets');
    });
  });
}
