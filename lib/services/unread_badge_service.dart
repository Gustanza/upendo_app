import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/category_model.dart';
import '../models/notification_model.dart';
import '../utils/post_group_unread.dart';
import '../utils/unread_counts.dart';
import 'category_service.dart';
import 'notification_service.dart';

/// Unread counts shown as badges on categories and posts.
///
/// An "activity" is either a new post (its created_at) or a notification
/// about a post (comment/like, carrying postId). An activity counts as unread
/// for a post until that post is opened, and for a category until that
/// category — or the sub-category / post it belongs to — is opened. "Opened"
/// times live in SharedPreferences, so they are per-device.
///
/// Anything older than the first time this ran on the device is treated as
/// already seen, so existing users don't open the app to hundreds of badges.
///
/// Category groups show three counts ([groupCounts]): activity on their main
/// categories' posts, on their subcategories' posts, and new posts/chat
/// messages in user groups the user is a member of inside those
/// subcategories. User groups are found with one listener on
/// `userGroups where memberUids array-contains me` (memberUids and
/// lastActivityAt are maintained by Cloud Functions, see
/// functions/interactions/scopedFeeds.js); only a group whose lastActivityAt
/// is newer than when it was last opened (seen key `ug:{groupId}`) gets a
/// bounded one-off query for its new items. Counting rules are pure, in
/// utils/unread_counts.dart.
class UnreadBadgeService extends ChangeNotifier {
  UnreadBadgeService._();
  static final UnreadBadgeService instance = UnreadBadgeService._();

  static const _baselineKey = 'badge_baseline_ms';
  static const _seenKey = 'badge_seen';

  // Lazy, so badge widgets can be built (showing nothing) before/without
  // Firebase — e.g. in widget tests — as long as start() isn't called.
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  SharedPreferences? _prefs;
  String? _startedForUid;
  int _baselineMs = 0;
  Map<String, int> _seen = {};

  // postId → time of the post's creation (only posts newer than baseline).
  final Map<String, int> _newPostTimes = {};
  // postId → times of notifications about that post.
  final Map<String, List<int>> _notifTimes = {};
  // postId → category_id, for every post that has activity.
  final Map<String, String> _postCategory = {};
  // categoryId → parentId (null for top-level).
  Map<String, String?> _parentOf = {};
  // main categoryId → categoryGroups id (absent when ungrouped).
  Map<String, String?> _groupOf = {};

  // User groups the user is a member of: id → subcategoryId / server
  // lastActivityAt (ms, 0 when not set yet).
  final Map<String, String> _userGroupSub = {};
  final Map<String, int> _userGroupLastActivity = {};
  // id → running unread count since the group was last opened, built
  // incrementally (see UserGroupUnreadState) — absent = 0.
  final Map<String, UserGroupUnreadState> _userGroupState = {};
  // id → the lastActivityAt that _userGroupState is up to date with, so a
  // group is queried again only after new activity.
  final Map<String, int> _userGroupCountedActivity = {};
  // Groups with a query in flight; at most one per group, re-checked when
  // it finishes, so bursts of messages coalesce.
  final Set<String> _userGroupFetching = {};
  // Groups whose screen is open: their seen time follows new activity
  // instead of fetching (see enterUserGroup / leaveUserGroup).
  final Set<String> _openUserGroups = {};
  // Max posts and max messages fetched per query.
  static const _userGroupFetchLimit = 50;

  // groupId → counts; rebuilt lazily after every change (notifyListeners).
  Map<String, GroupUnreadCounts>? _groupCountsCache;

  final List<StreamSubscription> _subs = [];

  Future<void> start() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid == _startedForUid) return;
    _startedForUid = uid;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _newPostTimes.clear();
    _notifTimes.clear();
    _userGroupSub.clear();
    _userGroupLastActivity.clear();
    _userGroupState.clear();
    _userGroupCountedActivity.clear();
    _userGroupFetching.clear();

    _prefs = await SharedPreferences.getInstance();
    _baselineMs = _prefs!.getInt(_baselineKey) ?? 0;
    if (_baselineMs == 0) {
      _baselineMs = DateTime.now().millisecondsSinceEpoch;
      await _prefs!.setInt(_baselineKey, _baselineMs);
    }
    final raw = _prefs!.getString(_seenKey);
    _seen = raw == null
        ? {}
        : (jsonDecode(raw) as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toInt()));

    _subs.add(CategoryService().getCategories().listen(_onCategories));
    _subs.add(_db
        .collection('posts')
        .where('created_at',
            isGreaterThan:
                Timestamp.fromMillisecondsSinceEpoch(_baselineMs))
        .snapshots()
        .listen(_onNewPosts, onError: (e) => debugPrint('badge posts: $e')));
    _subs.add(NotificationService()
        .getNotifications()
        .listen(_onNotifications,
            onError: (e) => debugPrint('badge notifs: $e')));
    // Single-field array-contains query — served by the automatic index.
    _subs.add(_db
        .collection('userGroups')
        .where('memberUids', arrayContains: uid)
        .snapshots()
        .listen(_onUserGroups,
            onError: (e) => debugPrint('badge user groups: $e')));
  }

  void _onCategories(List<Category> categories) {
    _parentOf = {for (final c in categories) c.id: c.parentId};
    _groupOf = {
      for (final c in categories)
        if (c.isMain && c.groupId != null) c.id: c.groupId,
    };
    notifyListeners();
  }

  void _onUserGroups(QuerySnapshot<Map<String, dynamic>> snap) {
    final present = <String>{};
    for (final d in snap.docs) {
      final data = d.data();
      present.add(d.id);
      _userGroupSub[d.id] = data['subcategoryId'] as String? ?? '';
      _userGroupLastActivity[d.id] =
          (data['lastActivityAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
    }
    // Left / removed / deleted groups.
    for (final id in _userGroupSub.keys.toList()) {
      if (present.contains(id)) continue;
      _userGroupSub.remove(id);
      _userGroupLastActivity.remove(id);
      _userGroupState.remove(id);
      _userGroupCountedActivity.remove(id);
    }
    for (final id in present) {
      _refreshUserGroup(id);
    }
    notifyListeners();
  }

  /// Brings a user group's unread count up to date with its
  /// lastActivityAt: queries only items newer than those already counted,
  /// and only after new activity (or a change of seen time, which resets
  /// the count).
  void _refreshUserGroup(String groupId) {
    final uid = _startedForUid;
    final lastActivity = _userGroupLastActivity[groupId];
    if (uid == null || lastActivity == null) return;
    final key = 'ug:$groupId';
    if (_openUserGroups.contains(groupId)) {
      // Being read right now: what arrives is seen, no query needed.
      if (lastActivity > _seenAt(key)) _stampSeen(key);
      _userGroupState.remove(groupId);
      _userGroupCountedActivity.remove(groupId);
      return;
    }
    final seen = _seenAt(key);
    if (!userGroupMayHaveUnread(lastActivityMs: lastActivity, seenMs: seen)) {
      _userGroupState.remove(groupId);
      _userGroupCountedActivity.remove(groupId);
      return;
    }
    final state = _userGroupState[groupId];
    if (state == null || state.seenMs != seen) {
      _userGroupState[groupId] = UserGroupUnreadState.since(seen);
      _userGroupCountedActivity.remove(groupId);
    }
    if (_userGroupCountedActivity[groupId] == lastActivity) return;
    if (_userGroupState[groupId]!.full) {
      _userGroupCountedActivity[groupId] = lastActivity;
      return;
    }
    if (_userGroupFetching.contains(groupId)) return; // re-checked after
    _fetchUserGroupUnread(groupId, uid);
  }

  Future<void> _fetchUserGroupUnread(String groupId, String uid) async {
    _userGroupFetching.add(groupId);
    final activity = _userGroupLastActivity[groupId];
    final before = _userGroupState[groupId]!;
    final ref = _db.collection('userGroups').doc(groupId);
    Timestamp at(int us) =>
        Timestamp(us ~/ 1000000, (us % 1000000) * 1000);
    Query<Map<String, dynamic>> newer(String sub, int cursorUs) => ref
        .collection(sub)
        .where('createdAt', isGreaterThan: at(cursorUs))
        .limit(_userGroupFetchLimit);
    UserGroupUnreadState? after;
    var hitLimit = false;
    try {
      final results = await Future.wait([
        newer('posts', before.postsCursorUs).get(),
        newer('messages', before.messagesCursorUs).get(),
      ]);
      Iterable<UserGroupFetchedItem> items(
              QuerySnapshot<Map<String, dynamic>> snap, String authorField) =>
          snap.docs.map((d) {
            final ts = d.data()['createdAt'] as Timestamp?;
            return (
              authorId: d.data()[authorField] as String? ?? '',
              us: ts == null ? 0 : ts.seconds * 1000000 + ts.nanoseconds ~/ 1000,
            );
          });
      after = before.addFetched(
        posts: items(results[0], 'authorId'),
        messages: items(results[1], 'senderId'),
        myUid: uid,
      );
      hitLimit = results.any((r) => r.docs.length >= _userGroupFetchLimit);
    } catch (e) {
      // E.g. permission-denied right after leaving, before the server has
      // removed us from memberUids. Not retried until new activity.
      debugPrint('badge user group $groupId: $e');
    }
    if (_startedForUid != uid) return; // signed in as someone else
    _userGroupFetching.remove(groupId);
    // Applied only if the count wasn't reset meanwhile (group opened).
    if (identical(_userGroupState[groupId], before)) {
      if (after != null) _userGroupState[groupId] = after;
      // A full page may have more behind it: leave it "not up to date" so
      // the re-check below fetches the next page.
      if (after == null || !hitLimit) {
        _userGroupCountedActivity[groupId] = activity ?? 0;
      }
      notifyListeners();
    }
    // Activity that arrived during the query, a next page, or a reset.
    _refreshUserGroup(groupId);
  }

  void _onNewPosts(QuerySnapshot<Map<String, dynamic>> snap) {
    _newPostTimes.clear();
    for (final d in snap.docs) {
      final ts = d.data()['created_at'] as Timestamp?;
      if (ts == null) continue;
      _newPostTimes[d.id] = ts.millisecondsSinceEpoch;
      _postCategory[d.id] = (d.data()['category_id'] as String?) ?? '';
    }
    notifyListeners();
  }

  Future<void> _onNotifications(List<AppNotification> notifications) async {
    _notifTimes.clear();
    for (final n in notifications) {
      final postId = n.postId;
      final ms = n.createdAt?.millisecondsSinceEpoch ?? 0;
      if (postId == null || ms <= _baselineMs) continue;
      _notifTimes.putIfAbsent(postId, () => []).add(ms);
    }
    notifyListeners();

    // Resolve categories for posts we only know about via notifications.
    final missing =
        _notifTimes.keys.where((id) => !_postCategory.containsKey(id)).toList();
    for (var i = 0; i < missing.length; i += 30) {
      final chunk = missing.sublist(i, (i + 30).clamp(0, missing.length));
      try {
        final snap = await _db
            .collection('posts')
            .where(FieldPath.documentId, whereIn: chunk)
            .get();
        for (final d in snap.docs) {
          _postCategory[d.id] = (d.data()['category_id'] as String?) ?? '';
        }
      } catch (e) {
        debugPrint('badge post lookup: $e');
      }
    }
    if (missing.isNotEmpty) notifyListeners();
  }

  int _seenAt(String key) => _seen[key] ?? _baselineMs;

  /// When [key] was last marked seen (epoch ms), or the install baseline.
  /// Keys: `c:{categoryId}`, `p:{postId}`, `ug:{userGroupId}`,
  /// `pg:{postGroupId}`.
  int seenAt(String key) => _seenAt(key);

  /// Activity older than this (epoch ms) is never unread on this device.
  int get baselineMs => _baselineMs;

  /// Marks [key] (see [seenAt]) as seen now.
  void markSeen(String key) => _markSeen(key);

  Iterable<UnreadActivity> _activities() sync* {
    for (final e in _newPostTimes.entries) {
      yield (postId: e.key, ms: e.value);
    }
    for (final e in _notifTimes.entries) {
      for (final ms in e.value) {
        yield (postId: e.key, ms: ms);
      }
    }
  }

  /// Notifies listeners and drops derived caches — every data change goes
  /// through here.
  @override
  void notifyListeners() {
    _groupCountsCache = null;
    super.notifyListeners();
  }

  /// Unread activity on a single post.
  int postCount(String postId) {
    final seen = _seenAt('p:$postId');
    var n = 0;
    final created = _newPostTimes[postId];
    if (created != null && created > seen) n++;
    for (final ms in _notifTimes[postId] ?? const <int>[]) {
      if (ms > seen) n++;
    }
    return n;
  }

  /// Unread activity in a category: its own posts, plus its subcategories'
  /// posts for a main category, plus its parent main's posts for a
  /// subcategory (they're listed in its Topics tab too).
  int categoryCount(String categoryId) => countCategoryUnread(
        categoryId: categoryId,
        activities: _activities(),
        postCategory: _postCategory,
        parentOf: _parentOf,
        seenAt: _seenAt,
      );

  /// Unread counts of a category group, split into main categories,
  /// subcategories and the user's user groups. See computeGroupUnreadCounts.
  GroupUnreadCounts groupCounts(String groupId) {
    final all = _groupCountsCache ??= computeGroupUnreadCounts(
      activities: _activities(),
      postCategory: _postCategory,
      parentOf: _parentOf,
      groupOf: _groupOf,
      seenAt: _seenAt,
      userGroups: [
        for (final e in _userGroupState.entries)
          (subcategoryId: _userGroupSub[e.key] ?? '', unread: e.value.count),
      ],
    );
    return all[groupId] ?? GroupUnreadCounts.zero;
  }

  /// Unread posts + chat messages in a user group the user is a member of.
  int userGroupCount(String userGroupId) =>
      _userGroupState[userGroupId]?.count ?? 0;

  /// Called when a user group screen is opened: marks it seen, and while
  /// it stays open new activity is marked seen too instead of queried.
  void enterUserGroup(String userGroupId) {
    _openUserGroups.add(userGroupId);
    _markSeen('ug:$userGroupId');
  }

  /// Called when a user group screen is left, so what arrived while it was
  /// open doesn't count either.
  void leaveUserGroup(String userGroupId) {
    _openUserGroups.remove(userGroupId);
    _markSeen('ug:$userGroupId');
  }

  void markUserGroupSeen(String userGroupId) => _markSeen('ug:$userGroupId');

  void markCategorySeen(String categoryId) => _markSeen('c:$categoryId');
  void markPostSeen(String postId) => _markSeen('p:$postId');

  // ── Post groups (Topic Collections) — seen key 'pg:<groupId>' ──────────
  // Counting rules live in utils/post_group_unread.dart (pure, tested).

  bool _creationUnread(String postId) {
    final created = _newPostTimes[postId];
    return created != null && created > _seenAt('p:$postId');
  }

  /// Unread activity on a post group's posts plus posts added to it since
  /// it was last opened.
  int postGroupCount(
          String groupId, List<String> postIds, Map<String, int> postAddedAtMs) =>
      countPostGroupUnread(
        postIds: postIds,
        postAddedAtMs: postAddedAtMs,
        groupSeenMs: _seenAt('pg:$groupId'),
        postCount: postCount,
        postSeenMs: (id) => _seenAt('p:$id'),
        creationUnread: _creationUnread,
      );

  /// Posts added to a group since it was last opened (for "New" labels —
  /// read it before [markPostGroupSeen]).
  List<String> postGroupNewlyAddedIds(
          String groupId, List<String> postIds, Map<String, int> postAddedAtMs) =>
      postGroupNewlyAdded(
        postIds: postIds,
        postAddedAtMs: postAddedAtMs,
        groupSeenMs: _seenAt('pg:$groupId'),
        postSeenMs: (id) => _seenAt('p:$id'),
        creationUnread: _creationUnread,
      );

  void markPostGroupSeen(String groupId) => _markSeen('pg:$groupId');

  /// Records [key] as seen now, without refreshing anything.
  void _stampSeen(String key) {
    _seen[key] = DateTime.now().millisecondsSinceEpoch;
    _prefs?.setString(_seenKey, jsonEncode(_seen));
  }

  void _markSeen(String key) {
    _stampSeen(key);
    _groupCountsCache = null;
    if (key.startsWith('ug:')) _refreshUserGroup(key.substring(3));
    // Deferred: this is called from initState of a screen being pushed,
    // i.e. mid-build, where synchronously rebuilding listeners would throw.
    scheduleMicrotask(notifyListeners);
  }
}
