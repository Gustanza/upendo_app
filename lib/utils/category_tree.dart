import '../models/category_group_model.dart';
import '../models/category_model.dart';
import '../services/locale_controller.dart';
import 'category_order.dart';

/// The 3-level category hierarchy (group → main → sub) computed from the
/// flat `categories` and `categoryGroups` collections. Pure, so Explore,
/// Home and the group screen agree on it and it's unit-tested
/// (test/category_tree_test.dart).
///
/// Backward compatible: main categories without a groupId — or whose
/// groupId points at a group that no longer exists — are "ungrouped" and
/// shown directly, exactly like before groups existed. Groups with no main
/// categories are hidden so a tap never leads to an empty screen.
///
/// Every list it hands out is sorted for display: groups by order then
/// name, main categories and subcategories by category_order.dart (admin
/// `order` first, then natural name). Sorting depends on the UI language
/// (names are localized), and the same tree object outlives a language
/// switch (it's re-emitted only on Firestore changes), so sorted lists are
/// computed lazily and cached per language.
class CategoryTree {
  final List<Category> all;
  // Visible (non-empty) groups, unsorted.
  final List<CategoryGroup> _visibleGroups;
  // Unsorted; read through mainsIn / ungroupedMainsIn / childrenOf.
  final Map<String, List<Category>> _mainsByGroup;
  final List<Category> _ungroupedMains;
  final Map<String, List<Category>> _childrenByParent;

  CategoryTree._({
    required this.all,
    required List<CategoryGroup> visibleGroups,
    required Map<String, List<Category>> mainsByGroup,
    required List<Category> ungroupedMains,
    required Map<String, List<Category>> childrenByParent,
  })  : _visibleGroups = visibleGroups,
        _mainsByGroup = mainsByGroup,
        _ungroupedMains = ungroupedMains,
        _childrenByParent = childrenByParent;

  factory CategoryTree.build(List<Category> categories, List<CategoryGroup> groups) {
    final groupIds = groups.map((g) => g.id).toSet();
    final mainsByGroup = <String, List<Category>>{};
    final ungrouped = <Category>[];
    final children = <String, List<Category>>{};
    for (final c in categories) {
      final parentId = c.parentId;
      if (parentId != null) {
        (children[parentId] ??= []).add(c);
        continue;
      }
      final groupId = c.groupId;
      if (groupId != null && groupIds.contains(groupId)) {
        (mainsByGroup[groupId] ??= []).add(c);
      } else {
        ungrouped.add(c);
      }
    }
    final visibleGroups =
        groups.where((g) => mainsByGroup.containsKey(g.id)).toList();
    return CategoryTree._(
      all: categories,
      visibleGroups: visibleGroups,
      mainsByGroup: mainsByGroup,
      ungroupedMains: ungrouped,
      childrenByParent: children,
    );
  }

  static String get _currentLanguage =>
      LocaleController.instance.locale.languageCode;

  // Sorted lists, keyed by "<lang>|<which list>". Each Firestore emission
  // builds a fresh tree, so this never goes stale.
  final Map<String, List<Object>> _sortedCache = {};

  List<T> _cached<T extends Object>(String key, List<T> Function() sort) =>
      (_sortedCache[key] ??= sort()) as List<T>;

  /// Visible groups sorted by order, then by name in the current UI language
  /// (LocaleController). Widgets should prefer
  /// `groupsFor(context.contentLanguageCode)` so sort and labels share one
  /// language source and rebuild together.
  List<CategoryGroup> get groups => groupsFor(_currentLanguage);

  /// Visible groups sorted by order, then by name in [lang].
  List<CategoryGroup> groupsFor(String lang) => _cached(
      '$lang|groups', () => sortGroups(_visibleGroups, languageCode: lang));

  /// Order ascending, then localized name (natural, case-insensitive), then
  /// id for a deterministic result.
  static List<CategoryGroup> sortGroups(
    Iterable<CategoryGroup> groups, {
    required String languageCode,
  }) {
    return List.unmodifiable(groups.toList()
      ..sort((a, b) {
        final byOrder = a.order.compareTo(b.order);
        if (byOrder != 0) return byOrder;
        final byName = naturalCompare(
            a.displayNameIn(languageCode), b.displayNameIn(languageCode));
        return byName != 0 ? byName : a.id.compareTo(b.id);
      }));
  }

  /// Main categories of [groupId] in display order (category_order.dart),
  /// named in [languageCode] (default: the current UI language).
  List<Category> mainsIn(String groupId, {String? languageCode}) {
    final lang = languageCode ?? _currentLanguage;
    return _cached('$lang|g:$groupId', () {
      return sortCategoriesForDisplay(
          _mainsByGroup[groupId] ?? const <Category>[],
          languageCode: lang);
    });
  }

  /// Main categories not in any (existing) group, in display order for the
  /// current UI language. Widgets should prefer [ungroupedMainsIn].
  List<Category> get ungroupedMains => ungroupedMainsIn(_currentLanguage);

  List<Category> ungroupedMainsIn(String lang) => _cached('$lang|ungrouped',
      () => sortCategoriesForDisplay(_ungroupedMains, languageCode: lang));

  /// Subcategories of [parentId] in display order.
  List<Category> childrenOf(String parentId, {String? languageCode}) {
    final lang = languageCode ?? _currentLanguage;
    return _cached('$lang|c:$parentId', () {
      return sortCategoriesForDisplay(
          _childrenByParent[parentId] ?? const <Category>[],
          languageCode: lang);
    });
  }

  bool hasChildren(Category c) => _childrenByParent.containsKey(c.id);

  bool get hasGroups => _visibleGroups.isNotEmpty;
}
