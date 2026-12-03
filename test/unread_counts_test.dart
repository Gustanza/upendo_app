import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/models/post_model.dart';
import 'package:upendo_app/services/post_service.dart';
import 'package:upendo_app/utils/unread_counts.dart';

void main() {
  // Hierarchy used throughout:
  //   group G1: main M1 (subs S1a, S1b), main M2 (no subs)
  //   group G2: main M3 (sub S3)
  //   ungrouped: main M4 (sub S4)
  const parentOf = <String, String?>{
    'M1': null, 'S1a': 'M1', 'S1b': 'M1', 'M2': null,
    'M3': null, 'S3': 'M3',
    'M4': null, 'S4': 'M4',
  };
  const groupOf = <String, String?>{'M1': 'G1', 'M2': 'G1', 'M3': 'G2'};
  const baseline = 1000;

  int Function(String) seenFrom(Map<String, int> seen) =>
      (key) => seen[key] ?? baseline;

  UnreadActivity act(String postId, int ms) => (postId: postId, ms: ms);

  group('countCategoryUnread', () {
    const postCategory = {
      'pM1': 'M1', 'pS1a': 'S1a', 'pS1b': 'S1b', 'pM4': 'M4', 'pS4': 'S4', 'pGone': 'deleted',
    };
    final activities = [
      act('pM1', 2000), act('pS1a', 2000), act('pS1b', 2000), act('pS1b', 2100),
      act('pM4', 2000), act('pS4', 2000), act('pGone', 2000),
      act('pUnknown', 2000), // category not resolved yet
      act('pM1', 500), // older than the baseline
    ];

    int count(String id, [Map<String, int> seen = const {}]) => countCategoryUnread(
          categoryId: id,
          activities: activities,
          postCategory: postCategory,
          parentOf: parentOf,
          seenAt: seenFrom(seen),
        );

    test('a main counts its own and its subcategories\' posts', () {
      expect(count('M1'), 4);
      expect(count('M4'), 2);
      expect(count('M2'), 0);
    });

    test('a subcategory also counts its parent main\'s posts (Feature B)', () {
      expect(count('S1a'), 2); // pS1a + pM1
      expect(count('S1b'), 3); // 2 × pS1b + pM1
      expect(count('S4'), 2); // pS4 + pM4
    });

    test('a main\'s post in a sub badge: opening the main, the sub or the post clears it', () {
      // Opening the main clears the inherited pM1 but — as before — not the
      // subcategory's own post (the sub tiles keep showing where news is).
      expect(count('S1a', {'c:M1': 3000}), 1);
      expect(count('S1a', {'c:S1a': 3000}), 0);
      expect(count('S1a', {'p:pM1': 3000}), 1);
      // Opening a sibling subcategory doesn't clear anything here.
      expect(count('S1b', {'c:S1a': 3000}), 3);
      expect(count('S1b', {'p:pM1': 3000}), 2);
    });

    test('only activity newer than the seen time counts', () {
      expect(count('S1b', {'c:S1b': 2050}), 1); // pS1b@2100 only
      expect(count('M1', {'c:M1': 2050}), 1);
    });
  });

  group('computeGroupUnreadCounts', () {
    const postCategory = {
      'pM1': 'M1', 'pM2': 'M2', 'pS1a': 'S1a', 'pS1b': 'S1b',
      'pM3': 'M3', 'pS3': 'S3', 'pM4': 'M4', 'pS4': 'S4', 'pGone': 'deleted',
    };
    final activities = [
      act('pM1', 2000), act('pM1', 2100), act('pM2', 2000),
      act('pS1a', 2000), act('pS1b', 2000),
      act('pM3', 2000), act('pS3', 2000),
      act('pM4', 2000), act('pS4', 2000), act('pGone', 2000),
    ];

    Map<String, GroupUnreadCounts> compute({
      Map<String, int> seen = const {},
      List<({String subcategoryId, int unread})> userGroups = const [],
    }) =>
        computeGroupUnreadCounts(
          activities: activities,
          postCategory: postCategory,
          parentOf: parentOf,
          groupOf: groupOf,
          seenAt: seenFrom(seen),
          userGroups: userGroups,
        );

    test('splits activity into mains and subs; each activity counts once', () {
      final r = compute();
      expect(r['G1'], const GroupUnreadCounts(mains: 3, subs: 2));
      expect(r['G2'], const GroupUnreadCounts(mains: 1, subs: 1));
      // Ungrouped mains and deleted categories belong to no group.
      expect(r.keys, unorderedEquals(['G1', 'G2']));
      expect(r['G1']!.total, 5);
    });

    test('seen rules match the main tiles: opening a main clears its subs too', () {
      expect(compute(seen: {'c:M1': 3000})['G1'], const GroupUnreadCounts(mains: 1));
      expect(compute(seen: {'c:S1a': 3000})['G1'], const GroupUnreadCounts(mains: 3, subs: 1));
      expect(compute(seen: {'p:pM1': 3000})['G1'], const GroupUnreadCounts(mains: 1, subs: 2));
      expect(compute(seen: {'c:M1': 2050})['G1'], const GroupUnreadCounts(mains: 2));
    });

    test('mains + subs equals the sum of the group\'s main tile badges', () {
      for (final seen in [
        <String, int>{},
        {'c:S1a': 3000},
        {'p:pM1': 2050, 'c:M2': 2500},
      ]) {
        final r = compute(seen: seen)['G1'] ?? GroupUnreadCounts.zero;
        int tile(String id) => countCategoryUnread(
              categoryId: id,
              activities: activities,
              postCategory: postCategory,
              parentOf: parentOf,
              seenAt: seenFrom(seen),
            );
        expect(r.mains + r.subs, tile('M1') + tile('M2'), reason: '$seen');
      }
    });

    test('user groups count under the group of their subcategory\'s main', () {
      final r = compute(userGroups: [
        (subcategoryId: 'S1a', unread: 2),
        (subcategoryId: 'S1b', unread: 3),
        (subcategoryId: 'S3', unread: 1),
        (subcategoryId: 'S4', unread: 7), // ungrouped main → nowhere
        (subcategoryId: 'M1', unread: 9), // points at a main, not a sub
        (subcategoryId: 'deleted', unread: 9),
        (subcategoryId: '', unread: 9),
        (subcategoryId: 'S1a', unread: 0),
      ]);
      expect(r['G1']!.userGroups, 5);
      expect(r['G2']!.userGroups, 1);
      expect(r['G1']!.total, 10);
    });

    test('nothing unread → empty map; zero counts', () {
      final r = computeGroupUnreadCounts(
        activities: const [],
        postCategory: const {},
        parentOf: parentOf,
        groupOf: groupOf,
        seenAt: seenFrom(const {}),
      );
      expect(r, isEmpty);
      expect(GroupUnreadCounts.zero.total, 0);
    });
  });

  group('user group unread', () {
    test('needs a fetch only when lastActivityAt is newer than seen', () {
      expect(userGroupMayHaveUnread(lastActivityMs: 2000, seenMs: 1000), isTrue);
      expect(userGroupMayHaveUnread(lastActivityMs: 1000, seenMs: 1000), isFalse);
      expect(userGroupMayHaveUnread(lastActivityMs: 0, seenMs: 1000), isFalse);
    });

    test('counts others\' items newer than seen', () {
      final items = <UserGroupItem>[
        (authorId: 'bob', ms: 2000),
        (authorId: 'me', ms: 2000), // own
        (authorId: 'carol', ms: 900), // already seen
        (authorId: 'carol', ms: 1000), // exactly seen
        (authorId: '', ms: 3000), // unknown author still counts
      ];
      expect(countUserGroupUnread(items: items, myUid: 'me', seenMs: 1000), 2);
      expect(countUserGroupUnread(items: const [], myUid: 'me', seenMs: 1000), 0);
    });

    test('incremental state: cursors start at seen and only advance', () {
      final s0 = UserGroupUnreadState.since(1000);
      expect(s0.count, 0);
      expect(s0.postsCursorUs, 1000000);
      expect(s0.messagesCursorUs, 1000000);

      final s1 = s0.addFetched(
        posts: const [(authorId: 'bob', us: 2000500)],
        messages: const [
          (authorId: 'me', us: 3000000), // own: advances cursor, not counted
          (authorId: 'carol', us: 2500000),
        ],
        myUid: 'me',
      );
      expect(s1.count, 2);
      expect(s1.postsCursorUs, 2000500); // exact (sub-ms) cursor
      expect(s1.messagesCursorUs, 3000000);
      expect(s1.seenMs, 1000);

      // The next fetch only returns what's newer than the cursors, and adds
      // to the running count instead of recounting everything.
      final s2 = s1.addFetched(
        posts: const [],
        messages: const [(authorId: 'bob', us: 4000000)],
        myUid: 'me',
      );
      expect(s2.count, 3);
      expect(s2.postsCursorUs, 2000500);
      expect(s2.messagesCursorUs, 4000000);

      // Nothing returned: unchanged.
      final s3 = s2.addFetched(posts: const [], messages: const [], myUid: 'me');
      expect(s3.count, 3);
      expect(s3.messagesCursorUs, 4000000);
    });

    test('incremental state stops at the cap (badge shows 99+)', () {
      final many = [
        for (var i = 1; i <= 80; i++) (authorId: 'bob', us: 1000000 + i * 1000),
      ];
      final s = UserGroupUnreadState.since(1000)
          .addFetched(posts: many, messages: many, myUid: 'me');
      expect(s.count, UserGroupUnreadState.cap);
      expect(s.full, isTrue);
    });
  });

  group('PostService helpers (Feature B)', () {
    PostModel post(String id, String categoryId) => PostModel(
          id: id, title: id, subtitle: '', description: '', thumbnail: '',
          fileUrl: '', type: 'video', featured: false, hot: false, categoryId: categoryId,
        );

    test('a subcategory queries itself and its parent; a main only itself', () {
      expect(PostService.categoryPostIds('S1a', 'M1'), ['S1a', 'M1']);
      expect(PostService.categoryPostIds('M1', null), ['M1']);
      expect(PostService.categoryPostIds('M1', ''), ['M1']);
      expect(PostService.categoryPostIds('M1', 'M1'), ['M1']);
    });

    test('own posts first, each part in query order', () {
      final sorted = PostService.ownPostsFirst([
        post('a', 'M1'), post('b', 'S1a'), post('c', 'M1'), post('d', 'S1a'),
      ], 'S1a');
      expect(sorted.map((p) => p.id), ['b', 'd', 'a', 'c']);
    });
  });
}
