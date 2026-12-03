import 'package:flutter/material.dart';

import '../utils/localized_text.dart';

class Category {
  final String id;
  // Base name as typed by the admin — the fallback for every language.
  // Show [displayName] / [displayNameIn] to users, never this directly.
  final String name;
  // Optional per-language translations of [name] ({sw?, en?, fr?}), cleaned
  // by parseI18n (only supported codes with non-blank text).
  final Map<String, String> nameI18n;
  final int iconCode;
  final int colorHex;
  final bool isProtected;
  final String? passwordHash;
  // null/absent = top-level ("main") category. One level of nesting only —
  // a category referenced as someone's parentId is never itself expected to
  // have a parentId (enforced by the admin form, not by this model).
  final String? parentId;
  // Main categories only: the categoryGroups/{id} this main category is
  // listed under. null/absent (every pre-existing category) = ungrouped,
  // shown directly on Explore/Home as before — see category_tree.dart.
  final String? groupId;
  // Optional admin-set display order inside its list (the mains of a group,
  // the ungrouped mains, or the subcategories of a main). null/absent =
  // unordered: listed after the ordered ones — see category_order.dart.
  final int? order;

  Category({
    required this.id,
    required this.name,
    this.nameI18n = const {},
    this.iconCode = 0xe2cc, // folder
    this.colorHex = 0xFF1565C0, // blue[800]
    this.isProtected = false,
    this.passwordHash,
    this.parentId,
    this.groupId,
    this.order,
  });

  factory Category.fromFirestore(String id, Map<String, dynamic> data) {
    return Category(
      id: id,
      name: data['name'] ?? 'Unknown',
      nameI18n: parseI18n(data['nameI18n']),
      iconCode: data['iconCode'] ?? 0xe2cc,
      colorHex: data['colorHex'] ?? 0xFF1565C0,
      isProtected: data['isProtected'] ?? false,
      passwordHash: data['passwordHash'],
      parentId: data['parentId'] as String?,
      groupId: data['groupId'] as String?,
      order: parseOrder(data['order']),
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'name': name,
      if (nameI18n.isNotEmpty) 'nameI18n': nameI18n,
      'iconCode': iconCode,
      'colorHex': colorHex,
      'isProtected': isProtected,
      if (passwordHash != null) 'passwordHash': passwordHash,
      if (parentId != null) 'parentId': parentId,
      if (groupId != null) 'groupId': groupId,
      if (order != null) 'order': order,
    };
  }

  /// A Firestore `order` value as an int, or null when it's missing or not
  /// a finite number (the admin writes ints, but a hand-edited doc might
  /// hold a double or a string).
  static int? parseOrder(Object? raw) =>
      raw is num && raw.isFinite ? raw.toInt() : null;

  // Keys are the web Material Icons codepoints stored in Firestore by the Vue admin.
  // Values are Flutter Icons.* constants (different font, same visual icon).
  static const Map<int, IconData> _supportedIcons = {
    0xe88a: Icons.home,
    0xe87d: Icons.favorite,
    0xe838: Icons.star,
    0xe865: Icons.book,
    0xe80c: Icons.school,
    0xe405: Icons.music_note,
    0xeb43: Icons.fitness_center,
    0xe56c: Icons.restaurant,
    0xe548: Icons.local_hospital,
    0xeb3e: Icons.self_improvement,
    0xea30: Icons.sports,
    0xeaae: Icons.church,
    0xe7ef: Icons.group,
    0xe7fb: Icons.people,
    0xe8f9: Icons.work,
    0xe40a: Icons.brush,
    0xe412: Icons.photo,
    0xe430: Icons.wb_sunny,
    0xe564: Icons.terrain,
    0xe566: Icons.directions_run,
    0xe574: Icons.category,
    0xe406: Icons.nature,
    0xe53e: Icons.local_florist,
    0xeb67: Icons.child_care,
    0xe2cc: Icons.folder,
    0xe8b8: Icons.settings,
    0xe7fd: Icons.person,
    0xe0c9: Icons.chat,
    0xe55a: Icons.location_on,
    0xe2bd: Icons.cloud,
    0xe5c3: Icons.flag,
    0xe86f: Icons.map,
    0xe53b: Icons.store,
    0xe8b0: Icons.security,
    0xe3a9: Icons.explore,
    0xe54e: Icons.hotel,
  };

  /// Flutter icon for a web Material Icons codepoint stored by the admin
  /// (shared with CategoryGroup).
  static IconData iconFor(int code) => _supportedIcons[code] ?? Icons.folder;

  bool get isMain => parentId == null;

  /// Name in the app's current UI language (LocaleController), falling back
  /// to the base [name]. In widgets prefer
  /// `displayNameIn(context.contentLanguageCode)` so a language switch
  /// rebuilds them.
  String get displayName => localizedText(nameI18n, name);

  String displayNameIn(String languageCode) =>
      localizedText(nameI18n, name, languageCode: languageCode);

  /// Search match against the base name and every translation.
  bool matchesQuery(String query) => matchesLocalizedQuery(name, nameI18n, query);

  IconData get icon => iconFor(iconCode);
  Color get color => Color(colorHex);
}
