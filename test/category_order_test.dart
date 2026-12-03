import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/models/category_model.dart';
import 'package:upendo_app/utils/category_order.dart';

void main() {
  group('naturalCompare', () {
    int sign(int v) => v.sign;

    test('numbers compare by value, not character by character', () {
      expect(sign(naturalCompare('2. Faith', '10. Family')), -1);
      expect(sign(naturalCompare('10. Family', '2. Faith')), 1);
      expect(sign(naturalCompare('9', '10')), -1);
      expect(sign(naturalCompare('Part 9', 'Part 10')), -1);
      expect(sign(naturalCompare('v1.2', 'v1.10')), -1);
    });

    test('case-insensitive and ignores surrounding whitespace', () {
      expect(naturalCompare('apple', 'APPLE'), 0);
      expect(naturalCompare('  Apple ', 'apple'), 0);
      expect(sign(naturalCompare('apple', 'Banana')), -1);
      expect(sign(naturalCompare('Zebra', 'apple')), 1);
    });

    test('leading zeros do not matter; long digit runs do not overflow', () {
      expect(naturalCompare('007', '7'), 0);
      expect(sign(naturalCompare('008', '7')), 1);
      expect(sign(naturalCompare('0', '00001')), -1);
      expect(
        sign(naturalCompare('123456789012345678901234567890',
            '123456789012345678901234567891')),
        -1,
      );
      expect(sign(naturalCompare('99999999999999999999999', '100000000000000000000000')), -1);
    });

    test('a prefix sorts first', () {
      expect(sign(naturalCompare('Health', 'Health & Wellness')), -1);
      expect(sign(naturalCompare('', 'a')), -1);
      expect(naturalCompare('', ''), 0);
      expect(sign(naturalCompare('1', '1a')), -1);
    });

    test('names with emojis after the number sort by number', () {
      final names = [
        '14. 📱 Relationships and Social Media',
        '4. 💍 Marriage',
        '24. 🧘 Self care',
        '1. 🙏 Faith',
        '6. 👶 Parenting',
        '15. 💼 Work',
        '5. ❤️ Love',
        '13. 🎓 School',
      ]..sort(naturalCompare);
      expect(names.map((n) => n.split('.').first), ['1', '4', '5', '6', '13', '14', '15', '24']);
    });

    test('same number, different emoji/text: compared by the rest', () {
      expect(sign(naturalCompare('4. 💍 Marriage', '4. 💍 Marriage advice')), -1);
      expect(naturalCompare('4. 💍 Marriage', '4. 💍 MARRIAGE'), 0);
      expect(naturalCompare('4. 💍 Marriage', '4. 📱 Marriage'), isNot(0));
    });

    test('digits before letters before emoji-led names', () {
      final names = ['💍 Marriage', 'Apple', '3. Three']..sort(naturalCompare);
      expect(names, ['3. Three', 'Apple', '💍 Marriage']);
    });

    test('is a consistent ordering (antisymmetric)', () {
      const samples = ['a2', 'a10', 'A2b', 'a02', '10', '9', '', 'b', '💍', 'é'];
      for (final a in samples) {
        for (final b in samples) {
          expect(naturalCompare(a, b).sign, -naturalCompare(b, a).sign, reason: '$a vs $b');
        }
      }
    });
  });

  group('compareByOrderThenName', () {
    test('ordered before unordered, ascending order', () {
      expect(compareByOrderThenName(orderA: 30, nameA: 'Z', orderB: null, nameB: 'A'), lessThan(0));
      expect(compareByOrderThenName(orderA: null, nameA: 'A', orderB: 30, nameB: 'Z'), greaterThan(0));
      expect(compareByOrderThenName(orderA: 10, nameA: 'Z', orderB: 20, nameB: 'A'), lessThan(0));
      expect(compareByOrderThenName(orderA: -5, nameA: 'Z', orderB: 0, nameB: 'A'), lessThan(0));
    });

    test('ties (same order or both unordered) fall back to the natural name', () {
      expect(compareByOrderThenName(orderA: 10, nameA: '10. B', orderB: 10, nameB: '2. A'), greaterThan(0));
      expect(compareByOrderThenName(orderA: null, nameA: '2. A', orderB: null, nameB: '10. B'), lessThan(0));
      expect(compareByOrderThenName(orderA: null, nameA: 'same', orderB: null, nameB: 'Same'), 0);
    });
  });

  group('sortCategoriesForDisplay', () {
    Category cat(String id, String name, {int? order, Map<String, String> i18n = const {}}) =>
        Category(id: id, name: name, order: order, nameI18n: i18n);

    test('the client example: mixed numbered names, no order → numeric order', () {
      final sorted = sortCategoriesForDisplay([
        cat('a', '4. 💍 Marriage'),
        cat('b', '14. 📱 Relationships and Social Media'),
        cat('c', '6. Parenting'),
        cat('d', '15. Work'),
        cat('e', '13. School'),
        cat('f', '24. Self care'),
        cat('g', '5. Love'),
        cat('h', '1. Faith'),
      ], languageCode: 'sw');
      expect(sorted.map((c) => c.id), ['h', 'a', 'g', 'c', 'e', 'b', 'd', 'f']);
    });

    test('admin order wins over names; unordered ones follow', () {
      final sorted = sortCategoriesForDisplay([
        cat('x', '1. First by name'),
        cat('y', 'Zed', order: 20),
        cat('z', 'Alpha', order: 10),
        cat('w', '2. Second by name'),
      ], languageCode: 'en');
      expect(sorted.map((c) => c.id), ['z', 'y', 'x', 'w']);
    });

    test('names are compared in the requested language', () {
      final list = [
        cat('afya', 'Afya', i18n: const {'en': 'Health'}),
        cat('imani', 'Imani', i18n: const {'en': 'Faith'}),
      ];
      expect(sortCategoriesForDisplay(list, languageCode: 'sw').map((c) => c.id), ['afya', 'imani']);
      expect(sortCategoriesForDisplay(list, languageCode: 'en').map((c) => c.id), ['imani', 'afya']);
    });

    test('identical order and name: deterministic by id', () {
      final a = sortCategoriesForDisplay([cat('b', 'Same', order: 1), cat('a', 'same', order: 1)], languageCode: 'en');
      final b = sortCategoriesForDisplay([cat('a', 'same', order: 1), cat('b', 'Same', order: 1)], languageCode: 'en');
      expect(a.map((c) => c.id), ['a', 'b']);
      expect(b.map((c) => c.id), ['a', 'b']);
    });

    test('returns a new unmodifiable list, input untouched', () {
      final input = [cat('b', 'B'), cat('a', 'A')];
      final sorted = sortCategoriesForDisplay(input, languageCode: 'en');
      expect(input.map((c) => c.id), ['b', 'a']);
      expect(() => sorted.add(cat('c', 'C')), throwsUnsupportedError);
    });

    test('sortCategoriesByName ignores order (search results)', () {
      final sorted = sortCategoriesByName([
        cat('b', '10. B', order: 1),
        cat('a', '2. A', order: 99),
      ], languageCode: 'en');
      expect(sorted.map((c) => c.id), ['a', 'b']);
    });
  });

  group('Category.order parsing', () {
    test('missing, null, non-numeric and non-finite → null; numbers → int', () {
      expect(Category.fromFirestore('x', const {}).order, isNull);
      expect(Category.fromFirestore('x', const {'order': null}).order, isNull);
      expect(Category.fromFirestore('x', const {'order': '10'}).order, isNull);
      expect(Category.fromFirestore('x', const {'order': double.nan}).order, isNull);
      expect(Category.fromFirestore('x', const {'order': double.infinity}).order, isNull);
      expect(Category.fromFirestore('x', const {'order': 30}).order, 30);
      expect(Category.fromFirestore('x', const {'order': 20.0}).order, 20);
    });

    test('toFirestore writes order only when set', () {
      expect(Category(id: 'x', name: 'X').toFirestore().containsKey('order'), isFalse);
      expect(Category(id: 'x', name: 'X', order: 10).toFirestore()['order'], 10);
    });
  });
}
