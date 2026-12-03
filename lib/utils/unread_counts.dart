/// Pure counting rules behind UnreadBadgeService's badges, kept free of
/// Firebase/SharedPreferences so they're unit-tested
/// (test/unread_counts_test.dart). The service owns the data (listeners,
/// seen times); these functions only decide what counts.
///
/// Vocabulary:
///  * activity — something new on an admin post (`posts/{id}`): the post's
///    creation, or a notification about it (comment/like). Identified by
///    the post id and a time in epoch ms.
///  * postCategory — postId → that post's category_id.
///  * parentOf — categoryId → parentId for EVERY known category (null for
///    a main category). A category missing from it no longer exists.
///  * groupOf — main categoryId → categoryGroups id (null/absent when the
///    main isn't in a group).
///  * seenAt(key) — when the user last opened something, in epoch ms, never
///    earlier than the install baseline. Keys: `c:{categoryId}`,
///    `p:{postId}`, `ug:{userGroupId}`.
library;

typedef UnreadActivity = ({String postId, int ms});

/// Something posted in a user group (a post or a chat message).
typedef UserGroupItem = ({String authorId, int ms});

/// Unread counts for one category group, split the way the client asked:
/// activity on posts of its main categories, on posts of their
/// subcategories, and in the user groups (inside those subcategories) the
/// user is a member of.
class GroupUnreadCounts {
  final int mains;
  final int subs;
  final int userGroups;

  const GroupUnreadCounts({this.mains = 0, this.subs = 0, this.userGroups = 0});

  static const zero = GroupUnreadCounts();

  int get total => mains + subs + userGroups;

  GroupUnreadCounts add({int mains = 0, int subs = 0, int userGroups = 0}) =>
      GroupUnreadCounts(
        mains: this.mains + mains,
        subs: this.subs + subs,
        userGroups: this.userGroups + userGroups,
      );

  @override
  bool operator ==(Object other) =>
      other is GroupUnreadCounts &&
      other.mains == mains &&
      other.subs == subs &&
      other.userGroups == userGroups;

  @override
  int get hashCode => Object.hash(mains, subs, userGroups);

  @override
  String toString() =>
      'GroupUnreadCounts(mains: $mains, subs: $subs, userGroups: $userGroups)';
}

int _latest(Iterable<int> times) => times.reduce((a, b) => a > b ? a : b);

/// Unread activity shown on category [categoryId]'s badge:
///  * activity on its own posts;
///  * for a main category, activity on its subcategories' posts;
///  * for a subcategory, activity on its parent main's posts too — those
///    posts are listed in the subcategory's Topics tab (Feature B).
/// An activity is unread when newer than the latest of: opening this
/// category, opening the post's own category, opening the post.
int countCategoryUnread({
  required String categoryId,
  required Iterable<UnreadActivity> activities,
  required Map<String, String> postCategory,
  required Map<String, String?> parentOf,
  required int Function(String key) seenAt,
}) {
  final myParent = parentOf[categoryId];
  var n = 0;
  for (final a in activities) {
    final postCat = postCategory[a.postId];
    if (postCat == null) continue;
    final inCategory = postCat == categoryId ||
        parentOf[postCat] == categoryId ||
        (myParent != null && postCat == myParent);
    if (!inCategory) continue;
    final seen = _latest([
      seenAt('c:$categoryId'),
      seenAt('c:$postCat'),
      seenAt('p:${a.postId}'),
    ]);
    if (a.ms > seen) n++;
  }
  return n;
}

/// Counts for every category group at once (groupId → counts; groups with
/// nothing unread are absent).
///
/// Each activity counts once, by its post's own category — not again in
/// every subcategory that shows a main's posts — and with the same seen
/// rule as that category's main tile badge, so a group's
/// `mains + subs` equals the sum of its main category badges:
///  * post on main M of the group → `mains`, seen = max(c:M, p:post);
///  * post on sub S of such a main M → `subs`,
///    seen = max(c:M, c:S, p:post).
/// [userGroups] gives, per user group the user is a member of, its
/// subcategory and its unread count (see [countUserGroupUnread]); it's
/// added to the group its subcategory's main belongs to.
Map<String, GroupUnreadCounts> computeGroupUnreadCounts({
  required Iterable<UnreadActivity> activities,
  required Map<String, String> postCategory,
  required Map<String, String?> parentOf,
  required Map<String, String?> groupOf,
  required int Function(String key) seenAt,
  Iterable<({String subcategoryId, int unread})> userGroups = const [],
}) {
  final result = <String, GroupUnreadCounts>{};
  void bump(String groupId, {int mains = 0, int subs = 0, int userGroups = 0}) {
    result[groupId] = (result[groupId] ?? GroupUnreadCounts.zero)
        .add(mains: mains, subs: subs, userGroups: userGroups);
  }

  for (final a in activities) {
    final postCat = postCategory[a.postId];
    if (postCat == null || !parentOf.containsKey(postCat)) continue;
    final parent = parentOf[postCat];
    final main = parent ?? postCat;
    final groupId = groupOf[main];
    if (groupId == null) continue;
    final seen = _latest([
      seenAt('c:$main'),
      if (parent != null) seenAt('c:$postCat'),
      seenAt('p:${a.postId}'),
    ]);
    if (a.ms <= seen) continue;
    if (parent == null) {
      bump(groupId, mains: 1);
    } else {
      bump(groupId, subs: 1);
    }
  }

  for (final g in userGroups) {
    if (g.unread <= 0) continue;
    // A user group lives in a subcategory; one pointed at a main (or at a
    // deleted category) has no place in the hierarchy and isn't counted.
    final main = parentOf[g.subcategoryId];
    if (main == null) continue;
    final groupId = groupOf[main];
    if (groupId == null) continue;
    bump(groupId, userGroups: g.unread);
  }
  return result;
}

/// Whether a user group may have unread items: its server-maintained
/// lastActivityAt is newer than when the user last opened it. Missing
/// lastActivityAt (0 — not backfilled yet) never counts.
bool userGroupMayHaveUnread({required int lastActivityMs, required int seenMs}) =>
    lastActivityMs > seenMs;

/// Unread posts/messages of a user group: newer than [seenMs] and not
/// written by the user themselves.
int countUserGroupUnread({
  required Iterable<UserGroupItem> items,
  required String myUid,
  required int seenMs,
}) =>
    items.where((i) => i.authorId != myUid && i.ms > seenMs).length;

/// A user-group post/message as fetched for the badge, with its createdAt
/// in epoch MICROseconds (Firestore's precision) so it can be used as an
/// exact query cursor without re-fetching the same item.
typedef UserGroupFetchedItem = ({String authorId, int us});

/// Running unread count of one user group, built incrementally: each fetch
/// asks only for items newer than the last one already counted (one cursor
/// per subcollection), so a new message costs one small query per member
/// instead of re-reading everything since the group was last opened.
/// Reset (with [UserGroupUnreadState.since]) whenever the seen time changes.
class UserGroupUnreadState {
  /// Counting stops here — badges show "99+" past 99 anyway — so a very
  /// busy unopened group stops costing reads.
  static const cap = 100;

  final int seenMs;
  final int count;
  final int postsCursorUs;
  final int messagesCursorUs;

  const UserGroupUnreadState({
    required this.seenMs,
    required this.count,
    required this.postsCursorUs,
    required this.messagesCursorUs,
  });

  factory UserGroupUnreadState.since(int seenMs) => UserGroupUnreadState(
        seenMs: seenMs,
        count: 0,
        postsCursorUs: seenMs * 1000,
        messagesCursorUs: seenMs * 1000,
      );

  bool get full => count >= cap;

  /// Adds the items returned by `createdAt > cursor` queries: others' items
  /// newer than seen count; every item (own ones too) advances its cursor.
  UserGroupUnreadState addFetched({
    required Iterable<UserGroupFetchedItem> posts,
    required Iterable<UserGroupFetchedItem> messages,
    required String myUid,
  }) {
    final seenUs = seenMs * 1000;
    var added = 0;
    var pc = postsCursorUs;
    var mc = messagesCursorUs;
    for (final p in posts) {
      if (p.us > pc) pc = p.us;
      if (p.authorId != myUid && p.us > seenUs) added++;
    }
    for (final m in messages) {
      if (m.us > mc) mc = m.us;
      if (m.authorId != myUid && m.us > seenUs) added++;
    }
    final total = count + added;
    return UserGroupUnreadState(
      seenMs: seenMs,
      count: total > cap ? cap : total,
      postsCursorUs: pc,
      messagesCursorUs: mc,
    );
  }
}
