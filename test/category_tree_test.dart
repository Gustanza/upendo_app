import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/models/category_group_model.dart';
import 'package:upendo_app/models/category_model.dart';
import 'package:upendo_app/utils/category_tree.dart';

void main() {
  Category cat(String id, {String? parentId, String? groupId, int? order, String? name}) =>
      Category(id: id, name: name ?? id, parentId: parentId, groupId: groupId, order: order);

  test('no groups at all → every main category is ungrouped (legacy data)', () {
    final tree = CategoryTree.build([
      cat('health'),
      cat('faith'),
      cat('nutrition', parentId: 'health'),
    ], const []);
    expect(tree.hasGroups, isFalse);
    // Sorted by name (no order set): faith, health.
    expect(tree.ungroupedMains.map((c) => c.id), ['faith', 'health']);
    expect(tree.hasChildren(tree.ungroupedMains.last), isTrue);
    expect(tree.hasChildren(tree.ungroupedMains.first), isFalse);
    expect(tree.childrenOf('health').map((c) => c.id), ['nutrition']);
    expect(tree.childrenOf('faith'), isEmpty);
  });

  test('main categories are listed under their group; subcategories never are', () {
    final groups = [CategoryGroup(id: 'life', name: 'Life')];
    final tree = CategoryTree.build([
      cat('health', groupId: 'life'),
      cat('faith'),
      // A stray groupId on a subcategory must not pull it to the top level.
      cat('nutrition', parentId: 'health', groupId: 'life'),
    ], groups);
    expect(tree.groups.map((g) => g.id), ['life']);
    expect(tree.mainsIn('life').map((c) => c.id), ['health']);
    expect(tree.ungroupedMains.map((c) => c.id), ['faith']);
  });

  test('a groupId pointing at a deleted group falls back to ungrouped', () {
    final tree = CategoryTree.build([cat('health', groupId: 'gone')], const []);
    expect(tree.ungroupedMains.map((c) => c.id), ['health']);
  });

  test('empty groups are hidden; groups sort by order then name', () {
    final groups = [
      CategoryGroup(id: 'b', name: 'Beta', order: 1),
      CategoryGroup(id: 'a', name: 'alpha', order: 1),
      CategoryGroup(id: 'z', name: 'Zed', order: 0),
      CategoryGroup(id: 'empty', name: 'Empty', order: -1),
    ];
    final tree = CategoryTree.build([
      cat('1', groupId: 'a'),
      cat('2', groupId: 'b'),
      cat('3', groupId: 'z'),
    ], groups);
    expect(tree.groups.map((g) => g.id), ['z', 'a', 'b']);
  });

  test('Category/CategoryGroup tolerate missing fields', () {
    final c = Category.fromFirestore('x', const {});
    expect(c.groupId, isNull);
    expect(c.isMain, isTrue);
    final g = CategoryGroup.fromFirestore('g', const {});
    expect(g.order, 0);
    expect(g.name, 'Unknown');
  });

  test('mains of a group, ungrouped mains and subcategories are in display order', () {
    final groups = [CategoryGroup(id: 'life', name: 'Life')];
    final tree = CategoryTree.build([
      cat('m4', name: '4. 💍 Marriage', groupId: 'life'),
      cat('m14', name: '14. 📱 Social Media', groupId: 'life'),
      cat('m6', name: '6. Parenting', groupId: 'life'),
      cat('m1', name: '1. Faith', groupId: 'life', order: 50),
      cat('u10', name: '10. Ten'),
      cat('u2', name: '2. Two'),
      cat('u9', name: '9. Nine', order: 1),
      cat('s15', name: '15. Sub', parentId: 'm4'),
      cat('s3', name: '3. Sub', parentId: 'm4'),
      cat('sx', name: 'Last', parentId: 'm4', order: 0),
    ], groups);
    // Ordered (m1) first, then natural name order.
    expect(tree.mainsIn('life', languageCode: 'en').map((c) => c.id), ['m1', 'm4', 'm6', 'm14']);
    expect(tree.ungroupedMainsIn('en').map((c) => c.id), ['u9', 'u2', 'u10']);
    expect(tree.childrenOf('m4', languageCode: 'en').map((c) => c.id), ['sx', 's3', 's15']);
    expect(tree.mainsIn('missing'), isEmpty);
  });

  test('sorting follows the requested language (cached per language)', () {
    final tree = CategoryTree.build([
      Category(id: 'afya', name: 'Afya', nameI18n: const {'en': 'Health'}),
      Category(id: 'imani', name: 'Imani', nameI18n: const {'en': 'Faith'}),
    ], const []);
    expect(tree.ungroupedMainsIn('sw').map((c) => c.id), ['afya', 'imani']);
    expect(tree.ungroupedMainsIn('en').map((c) => c.id), ['imani', 'afya']);
    expect(identical(tree.ungroupedMainsIn('en'), tree.ungroupedMainsIn('en')), isTrue);
  });

  test('group name ties sort naturally', () {
    final groups = [
      CategoryGroup(id: 'b', name: '10. B'),
      CategoryGroup(id: 'a', name: '2. A'),
    ];
    final tree = CategoryTree.build([cat('1', groupId: 'a'), cat('2', groupId: 'b')], groups);
    expect(tree.groupsFor('en').map((g) => g.id), ['a', 'b']);
  });
}
