import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/post_group_model.dart';
import '../models/post_model.dart';
import 'locale_controller.dart';

/// Reads post groups (`postGroups`, admin-managed, a handful of docs) and
/// the posts inside one group.
class PostGroupService {
  PostGroupService({FirebaseFirestore? db})
    : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// Firestore's limit on `whereIn` values.
  static const chunkSize = 30;

  /// Active groups in display order (sorted with the app's current
  /// language; widgets re-sort with their own context language via
  /// PostGroup.activeSorted so a language switch is reflected immediately).
  ///
  /// The whole collection is read and filtered here rather than queried by
  /// `isActive`, so docs missing the flag (= active) still show and no
  /// composite index is needed.
  Stream<List<PostGroup>> watchActiveGroups() {
    return _db.collection('postGroups').snapshots().map((snap) {
      final groups = snap.docs.map(
        (d) => PostGroup.fromFirestore(d.id, d.data()),
      );
      return PostGroup.activeSorted(
        groups,
        LocaleController.instance.locale.languageCode,
      );
    });
  }

  /// One group, live; emits null when it is deleted or deactivated.
  Stream<PostGroup?> watchGroup(String groupId) {
    return _db.collection('postGroups').doc(groupId).snapshots().map((d) {
      final data = d.data();
      if (!d.exists || data == null) return null;
      final group = PostGroup.fromFirestore(d.id, data);
      return group.isActive ? group : null;
    });
  }

  /// The posts with [ids], in the order of [ids]. Fetched in chunks of
  /// [chunkSize]; ids of deleted posts are skipped.
  Future<List<PostModel>> getPostsInOrder(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final chunks = chunkIds(ids, chunkSize);
    final snaps = await Future.wait(
      chunks.map(
        (chunk) => _db
            .collection('posts')
            .where(FieldPath.documentId, whereIn: chunk)
            .get(),
      ),
    );
    final byId = <String, PostModel>{
      for (final snap in snaps)
        for (final doc in snap.docs)
          doc.id: PostModel.fromMap(doc.id, doc.data()),
    };
    return orderByIds(ids, byId);
  }

  /// [ids] split into consecutive lists of at most [size] (dupes removed).
  static List<List<String>> chunkIds(List<String> ids, int size) {
    assert(size > 0);
    final unique = ids.toSet().toList();
    return [
      for (var i = 0; i < unique.length; i += size)
        unique.sublist(i, (i + size).clamp(0, unique.length)),
    ];
  }

  /// Values of [byId] in the order of [ids]; ids missing from [byId]
  /// (deleted posts) are skipped, repeated ids appear once.
  static List<T> orderByIds<T>(List<String> ids, Map<String, T> byId) {
    final seen = <String>{};
    return [
      for (final id in ids)
        if (seen.add(id) && byId.containsKey(id)) byId[id] as T,
    ];
  }
}
