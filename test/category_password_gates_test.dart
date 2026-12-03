import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/models/category_model.dart';
import 'package:upendo_app/utils/category_navigation.dart';

void main() {
  Category cat(String id, {String? parentId, bool isProtected = false}) =>
      Category(id: id, name: id, parentId: parentId, isProtected: isProtected);

  test('unprotected category opens without a password', () {
    expect(categoryPasswordGates(cat('m')), isEmpty);
  });

  test('protected category asks its own password', () {
    final m = cat('m', isProtected: true);
    expect(categoryPasswordGates(m), [m]);
  });

  test(
      'subcategory of a protected main opened directly (search) asks the '
      "main's password — its Topics tab lists the main's posts", () {
    final main = cat('m', isProtected: true);
    final sub = cat('s', parentId: 'm');
    expect(categoryPasswordGates(sub, parent: main), [main]);
  });

  test('protected sub of a protected main asks both, main first', () {
    final main = cat('m', isProtected: true);
    final sub = cat('s', parentId: 'm', isProtected: true);
    expect(categoryPasswordGates(sub, parent: main), [main, sub]);
  });

  test('subcategory opened from inside its (unlocked) main: no parent given', () {
    expect(categoryPasswordGates(cat('s', parentId: 'm')), isEmpty);
  });

  test('unprotected main or mismatched parent adds no gate', () {
    final sub = cat('s', parentId: 'm');
    expect(categoryPasswordGates(sub, parent: cat('m')), isEmpty);
    expect(categoryPasswordGates(sub, parent: cat('x', isProtected: true)),
        isEmpty);
  });
}
