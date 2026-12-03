/// Pure unread logic for post groups (Topic Collections), used by
/// UnreadBadgeService.postGroupCount / postGroupNewlyAdded. Kept free of
/// Firebase so it can be unit-tested with plain maps and times.
///
/// A post group's unread count is
///   (unread activity on each of its posts — UnreadBadgeService.postCount)
/// + (posts ADDED to the group after the user last looked).
///
/// "Added after the user last looked" means postAddedAt is newer than both
/// the last time the group was opened (`pg:<id>`, never earlier than the
/// install baseline) and the last time that post itself was opened — a
/// post the user already read elsewhere after it was added is not news.
/// A post whose own creation is still unread is already counted once by
/// postCount, so being added to the group doesn't count it a second time.
library;

/// Ids of [postIds] that were added to the group since the user last saw
/// it (see the file comment), in group order.
List<String> postGroupNewlyAdded({
  required List<String> postIds,
  required Map<String, int> postAddedAtMs,
  required int groupSeenMs,
  required int Function(String postId) postSeenMs,
  required bool Function(String postId) creationUnread,
}) {
  final result = <String>[];
  for (final id in postIds) {
    final added = postAddedAtMs[id];
    if (added == null) continue;
    final seen = groupSeenMs > postSeenMs(id) ? groupSeenMs : postSeenMs(id);
    if (added <= seen) continue;
    if (creationUnread(id)) continue;
    result.add(id);
  }
  return result;
}

/// Total unread count of a post group (see the file comment).
int countPostGroupUnread({
  required List<String> postIds,
  required Map<String, int> postAddedAtMs,
  required int groupSeenMs,
  required int Function(String postId) postCount,
  required int Function(String postId) postSeenMs,
  required bool Function(String postId) creationUnread,
}) {
  var n = 0;
  for (final id in postIds) {
    n += postCount(id);
  }
  return n +
      postGroupNewlyAdded(
        postIds: postIds,
        postAddedAtMs: postAddedAtMs,
        groupSeenMs: groupSeenMs,
        postSeenMs: postSeenMs,
        creationUnread: creationUnread,
      ).length;
}
