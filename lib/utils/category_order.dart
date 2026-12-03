import '../models/category_model.dart';

/// Display order for categories inside one list — the main categories of a
/// category group, the ungrouped main categories, or the subcategories of a
/// main category. Shared by CategoryTree (Explore, Home, the group screen and
/// the subcategory grid) so every screen agrees; the Vue admin mirrors it in
/// vue/src/utils/categoryOrder.js. Unit-tested in
/// test/category_order_test.dart.
///
/// Rule:
///  1. categories WITH an admin-set `order` first, ascending;
///  2. then categories without one;
///  3. ties (same order, or both unordered) by [naturalCompare] of the
///     displayed (localized) name, so "2. Faith" comes before "10. Family".
///  4. finally by id, so the result is deterministic (Dart's sort isn't
///     stable) even for two categories with identical names.

/// Case-insensitive "natural" string comparison: runs of ASCII digits are
/// compared by numeric value, everything else character by character
/// (UTF-16 code units, after lower-casing). Leading/trailing whitespace is
/// ignored.
///
///   naturalCompare('2. Faith', '10. Family') < 0
///   naturalCompare('Part 9', 'part 10') < 0
///   naturalCompare('007', '7') == 0   (leading zeros don't matter)
///
/// Consequences of comparing code units: names starting with a digit sort
/// before names starting with a letter, and names starting with an emoji
/// (surrogate pairs, 0xD800+) sort after both — e.g.
/// "4. 💍 Marriage" < "Apple" < "💍 Marriage". Diacritics are not folded
/// ("é" sorts after "z"), which is fine for the Swahili/English/French names
/// admins use.
int naturalCompare(String a, String b) {
  final x = a.trim().toLowerCase();
  final y = b.trim().toLowerCase();
  var i = 0;
  var j = 0;
  while (i < x.length && j < y.length) {
    final cx = x.codeUnitAt(i);
    final cy = y.codeUnitAt(j);
    if (_isDigit(cx) && _isDigit(cy)) {
      var xEnd = i;
      while (xEnd < x.length && _isDigit(x.codeUnitAt(xEnd))) {
        xEnd++;
      }
      var yEnd = j;
      while (yEnd < y.length && _isDigit(y.codeUnitAt(yEnd))) {
        yEnd++;
      }
      // Skip leading zeros (keeping at least one digit), then a longer run
      // is a bigger number; equal lengths compare digit by digit. No int
      // parsing, so arbitrarily long digit runs can't overflow.
      var xStart = i;
      while (xStart < xEnd - 1 && x.codeUnitAt(xStart) == 0x30) {
        xStart++;
      }
      var yStart = j;
      while (yStart < yEnd - 1 && y.codeUnitAt(yStart) == 0x30) {
        yStart++;
      }
      final byLength = (xEnd - xStart).compareTo(yEnd - yStart);
      if (byLength != 0) return byLength;
      for (var k = 0; k < xEnd - xStart; k++) {
        final d = x.codeUnitAt(xStart + k).compareTo(y.codeUnitAt(yStart + k));
        if (d != 0) return d;
      }
      i = xEnd;
      j = yEnd;
      continue;
    }
    if (cx != cy) return cx.compareTo(cy);
    i++;
    j++;
  }
  // One is a prefix of the other: the shorter one first.
  return (x.length - i).compareTo(y.length - j);
}

bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

/// Steps 1–3 of the rule above for two items described by their optional
/// order and displayed name. Returns 0 only for a real tie.
int compareByOrderThenName({
  required int? orderA,
  required String nameA,
  required int? orderB,
  required String nameB,
}) {
  if (orderA != null && orderB != null) {
    final byOrder = orderA.compareTo(orderB);
    if (byOrder != 0) return byOrder;
  } else if (orderA != null) {
    return -1;
  } else if (orderB != null) {
    return 1;
  }
  return naturalCompare(nameA, nameB);
}

/// The full rule for two categories, named in [languageCode].
int compareCategoriesForDisplay(
  Category a,
  Category b, {
  required String languageCode,
}) {
  final c = compareByOrderThenName(
    orderA: a.order,
    nameA: a.displayNameIn(languageCode),
    orderB: b.order,
    nameB: b.displayNameIn(languageCode),
  );
  return c != 0 ? c : a.id.compareTo(b.id);
}

/// A new, unmodifiable list of [categories] in display order.
List<Category> sortCategoriesForDisplay(
  Iterable<Category> categories, {
  required String languageCode,
}) {
  return List.unmodifiable(categories.toList()
    ..sort((a, b) =>
        compareCategoriesForDisplay(a, b, languageCode: languageCode)));
}

/// Search results mix mains and subcategories from different parents, where
/// the per-list `order` means nothing — so they're sorted by name only
/// (natural, localized), then id.
List<Category> sortCategoriesByName(
  Iterable<Category> categories, {
  required String languageCode,
}) {
  return List.unmodifiable(categories.toList()
    ..sort((a, b) {
      final c = naturalCompare(
          a.displayNameIn(languageCode), b.displayNameIn(languageCode));
      return c != 0 ? c : a.id.compareTo(b.id);
    }));
}
