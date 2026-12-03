import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import '../models/post_model.dart';

class PostService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static const String _searchPostsUrl =
      'https://searchposts-dcnp2gn42a-uc.a.run.app';

  Future<List<PostModel>> getFeaturedPosts({
    DocumentSnapshot? startAfter,
    int limit = 10,
  }) async {
    Query query = _db
        .collection('posts')
        .where('featured', isEqualTo: true)
        .limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    QuerySnapshot snapshot = await query.get();
    return snapshot.docs.map((doc) => PostModel.fromFirestore(doc)).toList();
  }

  Future<List<PostModel>> getHotPosts({
    DocumentSnapshot? startAfter,
    int limit = 10,
  }) async {
    Query query = _db
        .collection('posts')
        .where('hot', isEqualTo: true)
        .limit(limit);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    QuerySnapshot snapshot = await query.get();
    return snapshot.docs.map((doc) => PostModel.fromFirestore(doc)).toList();
  }

  // Helper to get the actual DocumentSnapshot for pagination
  Future<DocumentSnapshot?> getLastFeaturedDoc(
    DocumentSnapshot? startAfter,
  ) async {
    Query query = _db
        .collection('posts')
        .where('featured', isEqualTo: true)
        .limit(10);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    QuerySnapshot snapshot = await query.get();
    return snapshot.docs.isNotEmpty ? snapshot.docs.last : null;
  }

  Future<DocumentSnapshot?> getLastHotDoc(DocumentSnapshot? startAfter) async {
    Query query = _db
        .collection('posts')
        .where('hot', isEqualTo: true)
        .limit(10);

    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }

    QuerySnapshot snapshot = await query.get();
    return snapshot.docs.isNotEmpty ? snapshot.docs.last : null;
  }

  Future<PostModel?> getPostById(String postId) async {
    final doc = await _db.collection('posts').doc(postId).get();
    if (!doc.exists) return null;
    return PostModel.fromFirestore(doc);
  }

  /// Asks the server first so an offline device doesn't silently show a
  /// stale (often empty) cache as "no topics". Falls back to the cache when
  /// the server can't be reached; if that has nothing either, the original
  /// error is rethrown so the screen can say so and offer a retry.
  ///
  /// [inheritFromParentId]: for a subcategory, its main category's id —
  /// posts the admin put on a main category also show in every one of its
  /// subcategories (read time only, nothing is copied). Both are fetched in
  /// one `whereIn` query; the subcategory's own posts come first.
  Future<List<PostModel>> getPostsByCategory(
    String categoryId, {
    String? inheritFromParentId,
  }) async {
    final ids = categoryPostIds(categoryId, inheritFromParentId);
    final Query<Map<String, dynamic>> query = ids.length == 1
        ? _db.collection('posts').where('category_id', isEqualTo: categoryId)
        : _db.collection('posts').where('category_id', whereIn: ids);
    QuerySnapshot<Map<String, dynamic>> snapshot;
    try {
      snapshot = await query.get(const GetOptions(source: Source.server));
    } catch (_) {
      snapshot = await query.get(const GetOptions(source: Source.cache));
      if (snapshot.docs.isEmpty) rethrow;
    }
    return ownPostsFirst(
      snapshot.docs.map((doc) => PostModel.fromFirestore(doc)),
      categoryId,
    );
  }

  /// The category ids whose posts a category's Topics list shows: its own,
  /// plus its parent main's when it's a subcategory.
  static List<String> categoryPostIds(String categoryId, String? parentId) => [
        categoryId,
        if (parentId != null && parentId.isNotEmpty && parentId != categoryId)
          parentId,
      ];

  /// [posts] with those of [categoryId] first, each part keeping its
  /// original (query) order.
  static List<PostModel> ownPostsFirst(
      Iterable<PostModel> posts, String categoryId) {
    final own = <PostModel>[];
    final inherited = <PostModel>[];
    for (final p in posts) {
      (p.categoryId == categoryId ? own : inherited).add(p);
    }
    return [...own, ...inherited];
  }

  Future<List<PostModel>> searchPosts(String query) async {
    if (query.isEmpty) return [];

    final uri = Uri.parse(_searchPostsUrl).replace(
      queryParameters: {'q': query},
    );

    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('searchPosts failed: ${response.statusCode}');
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final results = (body['results'] as List<dynamic>? ?? []);

    return results
        .map((item) => PostModel.fromMap(
              item['id'] as String,
              item as Map<String, dynamic>,
            ))
        .toList();
  }

  Future<List<PostModel>> getPostsByIds(List<String> ids) async {
    if (ids.isEmpty) return [];

    // Firestore whereIn limit is 10, so if there are more we might need to chunk
    // or just handle up to 10 for now as a simple implementation.
    // For many apps, users don't save hundreds of posts immediately.
    // Let's implement chunking just in case.
    List<PostModel> posts = [];
    for (var i = 0; i < ids.length; i += 10) {
      var chunk = ids.sublist(i, i + 10 > ids.length ? ids.length : i + 10);
      QuerySnapshot snapshot = await _db
          .collection('posts')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      posts.addAll(
        snapshot.docs.map((doc) => PostModel.fromFirestore(doc)).toList(),
      );
    }
    return posts;
  }
}
