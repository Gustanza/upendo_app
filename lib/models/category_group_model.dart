import 'package:flutter/material.dart';

import '../utils/localized_text.dart';
import 'category_model.dart';

/// Top level of the category hierarchy: group → main categories →
/// subcategories. Lives in its own `categoryGroups` collection (managed
/// from the Vue admin); main categories point at it via Category.groupId.
class CategoryGroup {
  final String id;
  // Base name (fallback); show [displayName] / [displayNameIn] to users.
  final String name;
  // Optional translations of [name] ({sw?, en?, fr?}), cleaned by parseI18n.
  final Map<String, String> nameI18n;
  final int iconCode;
  final int colorHex;
  // Display order on Explore/Home (ascending), then by name.
  final int order;

  CategoryGroup({
    required this.id,
    required this.name,
    this.nameI18n = const {},
    this.iconCode = 0xe574, // category
    this.colorHex = 0xFF8B2942,
    this.order = 0,
  });

  factory CategoryGroup.fromFirestore(String id, Map<String, dynamic> data) {
    return CategoryGroup(
      id: id,
      name: data['name'] as String? ?? 'Unknown',
      nameI18n: parseI18n(data['nameI18n']),
      iconCode: (data['iconCode'] as num?)?.toInt() ?? 0xe574,
      colorHex: (data['colorHex'] as num?)?.toInt() ?? 0xFF8B2942,
      order: (data['order'] as num?)?.toInt() ?? 0,
    );
  }

  /// Name in the app's current UI language, falling back to [name].
  String get displayName => localizedText(nameI18n, name);

  String displayNameIn(String languageCode) =>
      localizedText(nameI18n, name, languageCode: languageCode);

  IconData get icon => Category.iconFor(iconCode);
  Color get color => Color(colorHex);
}
