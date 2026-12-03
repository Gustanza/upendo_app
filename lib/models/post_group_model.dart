import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../utils/category_order.dart' as category_order;
import '../utils/localized_text.dart';
import 'category_model.dart';

/// A curated collection of posts ("Makundi ya Mada" / Topic Collections),
/// created and ordered from the Vue admin (`postGroups/{id}`), shown on Home
/// under Hot Topics.
///
/// Every field except `name` may be missing on a doc (older docs, hand-made
/// docs), so parsing never throws and falls back to sensible defaults.
class PostGroup {
  final String id;
  // Base name (fallback); show [displayNameIn] to users.
  final String name;
  // Optional translations of [name] ({sw?, en?, fr?}), cleaned by parseI18n.
  final Map<String, String> nameI18n;
  // Base description; empty when the group has none.
  final String description;
  final Map<String, String> descriptionI18n;
  // Web Material Icons codepoint, like categories (see Category.iconFor).
  final int iconCode;
  final int colorHex;
  // Optional cover image; when null the card shows colour + icon.
  final String? coverUrl;
  // Display order (ascending). null = no order: listed after ordered groups.
  final int? order;
  // Missing = active, so a doc written without the flag still shows.
  final bool isActive;
  // Post ids in the admin-chosen order (deduplicated, blanks dropped).
  final List<String> postIds;
  // postId → when it was added to this group, in ms since epoch. Only posts
  // with a known (resolved) timestamp are present; drives "new in this
  // group" unread counts.
  final Map<String, int> postAddedAtMs;

  const PostGroup({
    required this.id,
    required this.name,
    this.nameI18n = const {},
    this.description = '',
    this.descriptionI18n = const {},
    this.iconCode = defaultIconCode,
    this.colorHex = defaultColorHex,
    this.coverUrl,
    this.order,
    this.isActive = true,
    this.postIds = const [],
    this.postAddedAtMs = const {},
  });

  static const int defaultIconCode = 0xe865; // book
  static const int defaultColorHex = 0xFF0077C2;

  factory PostGroup.fromFirestore(String id, Map<String, dynamic> data) {
    final rawName = data['name'];
    final rawDescription = data['description'];
    final rawCover = data['coverUrl'];
    final rawActive = data['isActive'];
    return PostGroup(
      id: id,
      name: rawName is String && rawName.trim().isNotEmpty
          ? rawName
          : 'Unknown',
      nameI18n: parseI18n(data['nameI18n']),
      description: rawDescription is String ? rawDescription.trim() : '',
      descriptionI18n: parseI18n(data['descriptionI18n']),
      iconCode: _asInt(data['iconCode']) ?? defaultIconCode,
      colorHex: _asInt(data['colorHex']) ?? defaultColorHex,
      coverUrl: rawCover is String && rawCover.trim().isNotEmpty
          ? rawCover.trim()
          : null,
      order: _asInt(data['order']),
      isActive: rawActive is bool ? rawActive : true,
      postIds: parsePostIds(data['postIds']),
      postAddedAtMs: parsePostAddedAt(data['postAddedAt']),
    );
  }

  static int? _asInt(Object? v) => v is num && v.isFinite ? v.toInt() : null;

  /// Ordered, de-duplicated, non-blank string ids from a raw Firestore
  /// array; anything else → empty list.
  static List<String> parsePostIds(Object? raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    final ids = <String>[];
    for (final v in raw) {
      if (v is! String || v.trim().isEmpty) continue;
      if (seen.add(v)) ids.add(v);
    }
    return ids;
  }

  /// `{postId: ms}` from a raw Firestore map of Timestamps. Entries whose
  /// value isn't a time — e.g. a serverTimestamp still pending in a local
  /// snapshot, which reads as null — are skipped.
  static Map<String, int> parsePostAddedAt(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    for (final e in raw.entries) {
      final key = e.key;
      final value = e.value;
      if (key is! String) continue;
      final ms = switch (value) {
        Timestamp t => t.millisecondsSinceEpoch,
        DateTime d => d.millisecondsSinceEpoch,
        num n when n.isFinite => n.toInt(),
        _ => null,
      };
      if (ms != null) out[key] = ms;
    }
    return out;
  }

  int get postCount => postIds.length;

  String displayNameIn(String languageCode) =>
      localizedText(nameI18n, name, languageCode: languageCode);

  /// Localized description, '' when the group has none in any language.
  String displayDescriptionIn(String languageCode) =>
      localizedText(descriptionI18n, description, languageCode: languageCode);

  IconData get icon => Category.iconFor(iconCode);
  Color get color => Color(colorHex);

  /// Display order — the same rule as categories (utils/category_order.dart):
  /// groups WITH an order first (ascending), then those without; ties broken
  /// by a natural, case-insensitive comparison of the localized name ("2. X"
  /// before "10. X"), then by id for stability.
  static int compare(PostGroup a, PostGroup b, String languageCode) {
    final c = category_order.compareByOrderThenName(
      orderA: a.order,
      nameA: a.displayNameIn(languageCode),
      orderB: b.order,
      nameB: b.displayNameIn(languageCode),
    );
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  /// Active groups only, in display order (see [compare]).
  static List<PostGroup> activeSorted(
    Iterable<PostGroup> groups,
    String languageCode,
  ) {
    return groups.where((g) => g.isActive).toList()
      ..sort((a, b) => compare(a, b, languageCode));
  }

  /// Natural, case-insensitive string comparison ("2. Faith" < "10. Family");
  /// the shared comparator from utils/category_order.dart.
  static int naturalCompare(String a, String b) =>
      category_order.naturalCompare(a, b);
}
