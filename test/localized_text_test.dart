import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/l10n/app_localizations.dart';
import 'package:upendo_app/models/category_group_model.dart';
import 'package:upendo_app/models/category_model.dart';
import 'package:upendo_app/services/locale_controller.dart';
import 'package:upendo_app/utils/category_tree.dart';
import 'package:upendo_app/utils/localized_text.dart';
import 'package:upendo_app/widgets/category_grid_tile.dart';

void main() {
  final controller = LocaleController.instance;
  late Locale saved;
  setUp(() => saved = controller.value);
  tearDown(() => controller.value = saved);

  group('parseI18n', () {
    test('keeps only supported codes with non-blank string values', () {
      expect(
        parseI18n({
          'sw': 'Afya',
          'en': '   ',
          'fr': 42,
          'de': 'Gesundheit',
          7: 'x',
        }),
        {'sw': 'Afya'},
      );
    });

    test('null / non-map → empty', () {
      expect(parseI18n(null), isEmpty);
      expect(parseI18n('Afya'), isEmpty);
      expect(parseI18n(['Afya']), isEmpty);
    });

    test('does not trim surviving values', () {
      expect(parseI18n({'en': ' Health '}), {'en': ' Health '});
    });
  });

  group('localizedText', () {
    const i18n = {'sw': 'Afya', 'en': 'Health', 'fr': 'Santé'};

    test('returns the translation for the requested language', () {
      expect(localizedText(i18n, 'Base', languageCode: 'sw'), 'Afya');
      expect(localizedText(i18n, 'Base', languageCode: 'en'), 'Health');
      expect(localizedText(i18n, 'Base', languageCode: 'fr'), 'Santé');
    });

    test('missing key → fallback', () {
      expect(localizedText({'sw': 'Afya'}, 'Base', languageCode: 'fr'), 'Base');
    });

    test('blank / whitespace-only translation → fallback', () {
      expect(localizedText({'en': ''}, 'Base', languageCode: 'en'), 'Base');
      expect(localizedText({'en': '  \n\t'}, 'Base', languageCode: 'en'), 'Base');
    });

    test('null / non-map i18n → fallback', () {
      expect(localizedText(null, 'Base', languageCode: 'en'), 'Base');
      expect(localizedText('Health', 'Base', languageCode: 'en'), 'Base');
      expect(localizedText(['Health'], 'Base', languageCode: 'en'), 'Base');
    });

    test('non-string values are ignored', () {
      expect(localizedText({'en': 5}, 'Base', languageCode: 'en'), 'Base');
      expect(localizedText({'en': {'x': 'y'}}, 'Base', languageCode: 'en'), 'Base');
      expect(localizedText({'en': null}, 'Base', languageCode: 'en'), 'Base');
    });

    test('unsupported language code is ignored', () {
      expect(localizedText({'de': 'Gesundheit'}, 'Base', languageCode: 'de'), 'Base');
    });

    test('works on raw Firestore maps (Map<String, dynamic>)', () {
      final Map<String, dynamic> raw = {'en': 'Health', 'sw': 3};
      expect(localizedText(raw, 'Base', languageCode: 'en'), 'Health');
      expect(localizedText(raw, 'Base', languageCode: 'sw'), 'Base');
    });

    test('languageCode defaults to LocaleController current language', () {
      controller.value = const Locale('fr');
      expect(localizedText(i18n, 'Base'), 'Santé');
      controller.value = const Locale('sw');
      expect(localizedText(i18n, 'Base'), 'Afya');
    });

    test('base text is returned untouched', () {
      expect(localizedText(null, '  Base  ', languageCode: 'en'), '  Base  ');
    });
  });

  group('matchesLocalizedQuery / Category.matchesQuery', () {
    final c = Category(
      id: 'h',
      name: 'Afya',
      nameI18n: const {'en': 'Health', 'fr': 'Santé'},
    );

    test('matches base name and every translation, case-insensitively', () {
      expect(c.matchesQuery('afy'), isTrue);
      expect(c.matchesQuery('HEAL'), isTrue);
      expect(c.matchesQuery('santé'), isTrue);
      expect(c.matchesQuery('food'), isFalse);
    });

    test('matches regardless of current UI language', () {
      controller.value = const Locale('sw');
      expect(c.matchesQuery('health'), isTrue);
      controller.value = const Locale('en');
      expect(c.matchesQuery('afya'), isTrue);
    });

    test('ignores junk in raw i18n', () {
      expect(matchesLocalizedQuery('Afya', {'de': 'Gesundheit', 'en': 4}, 'gesund'),
          isFalse);
      expect(matchesLocalizedQuery('Afya', null, 'afya'), isTrue);
    });
  });

  group('Category model', () {
    test('fromFirestore parses nameI18n and displayName follows the language', () {
      final c = Category.fromFirestore('h', {
        'name': 'Afya',
        'nameI18n': {'en': 'Health', 'fr': '  ', 'de': 'Gesundheit'},
      });
      expect(c.name, 'Afya');
      expect(c.nameI18n, {'en': 'Health'});
      expect(c.displayNameIn('en'), 'Health');
      expect(c.displayNameIn('fr'), 'Afya');
      expect(c.displayNameIn('sw'), 'Afya');
      controller.value = const Locale('en');
      expect(c.displayName, 'Health');
      controller.value = const Locale('sw');
      expect(c.displayName, 'Afya');
    });

    test('legacy doc without nameI18n (or a non-map one) falls back to name', () {
      final legacy = Category.fromFirestore('h', {'name': 'Afya'});
      expect(legacy.nameI18n, isEmpty);
      expect(legacy.displayNameIn('en'), 'Afya');
      final junk = Category.fromFirestore('h', {'name': 'Afya', 'nameI18n': 'Health'});
      expect(junk.nameI18n, isEmpty);
      expect(junk.displayNameIn('en'), 'Afya');
    });

    test('toFirestore includes nameI18n only when non-empty, and round-trips', () {
      final plain = Category(id: 'h', name: 'Afya');
      expect(plain.toFirestore().containsKey('nameI18n'), isFalse);

      final translated = Category(
        id: 'h',
        name: 'Afya',
        nameI18n: const {'en': 'Health', 'fr': 'Santé'},
        parentId: 'p',
      );
      final data = translated.toFirestore();
      expect(data['nameI18n'], {'en': 'Health', 'fr': 'Santé'});
      final back = Category.fromFirestore('h', data);
      expect(back.name, 'Afya');
      expect(back.nameI18n, translated.nameI18n);
      expect(back.parentId, 'p');
    });
  });

  group('CategoryGroup model', () {
    test('fromFirestore parses nameI18n; displayName per language', () {
      final g = CategoryGroup.fromFirestore('g', {
        'name': 'Maisha',
        'nameI18n': {'en': 'Life', 'fr': 'Vie', 'sw': ''},
      });
      expect(g.name, 'Maisha');
      expect(g.nameI18n, {'en': 'Life', 'fr': 'Vie'});
      expect(g.displayNameIn('en'), 'Life');
      expect(g.displayNameIn('fr'), 'Vie');
      expect(g.displayNameIn('sw'), 'Maisha');
      controller.value = const Locale('fr');
      expect(g.displayName, 'Vie');
    });

    test('legacy doc → empty nameI18n, base name everywhere', () {
      final g = CategoryGroup.fromFirestore('g', {'name': 'Maisha'});
      expect(g.nameI18n, isEmpty);
      expect(g.displayNameIn('en'), 'Maisha');
    });
  });

  group('CategoryTree group sorting by displayName', () {
    // Same order → sorted by name in the current language.
    final groups = [
      CategoryGroup(id: 'a', name: 'Afya', nameI18n: const {'en': 'Zealth'}),
      CategoryGroup(id: 'b', name: 'Zawadi', nameI18n: const {'en': 'Gifts'}),
      CategoryGroup(id: 'c', name: 'Imani'), // no translation → base name
    ];
    final cats = [
      Category(id: '1', name: '1', groupId: 'a'),
      Category(id: '2', name: '2', groupId: 'b'),
      Category(id: '3', name: '3', groupId: 'c'),
    ];

    test('sortGroups uses the given language', () {
      expect(CategoryTree.sortGroups(groups, languageCode: 'sw').map((g) => g.id),
          ['a', 'c', 'b']); // Afya, Imani, Zawadi
      expect(CategoryTree.sortGroups(groups, languageCode: 'en').map((g) => g.id),
          ['b', 'c', 'a']); // Gifts, Imani, Zealth
    });

    test('tree.groups re-sorts when the UI language changes', () {
      controller.value = const Locale('sw');
      final tree = CategoryTree.build(cats, groups);
      expect(tree.groups.map((g) => g.id), ['a', 'c', 'b']);
      controller.value = const Locale('en');
      expect(tree.groups.map((g) => g.id), ['b', 'c', 'a']);
    });

    test('order still wins over name', () {
      final ordered = [
        CategoryGroup(id: 'a', name: 'A', nameI18n: const {'en': 'A'}, order: 2),
        CategoryGroup(id: 'b', name: 'B', nameI18n: const {'en': 'B'}, order: 1),
      ];
      expect(CategoryTree.sortGroups(ordered, languageCode: 'en').map((g) => g.id),
          ['b', 'a']);
    });
  });

  testWidgets('CategoryGroupTile label follows a live language switch',
      (tester) async {
    controller.value = const Locale('en');
    final group = CategoryGroup(
      id: 'g',
      name: 'Maisha',
      nameI18n: const {'en': 'Life', 'fr': 'Vie'},
    );
    // A single widget instance, like a page cached by a route: it only
    // rebuilds because it depends on Localizations.
    final tile = Center(
      child: SizedBox(
        width: 120,
        height: 160,
        child: CategoryGroupTile(group: group, mainCount: 1, onTap: () {}),
      ),
    );
    await tester.pumpWidget(ValueListenableBuilder<Locale>(
      valueListenable: controller,
      builder: (_, locale, _) => MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: tile,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Life'), findsOneWidget);

    controller.value = const Locale('fr');
    await tester.pumpAndSettle();
    expect(find.text('Vie'), findsOneWidget);
    expect(find.text('Life'), findsNothing);

    controller.value = const Locale('sw');
    await tester.pumpAndSettle();
    expect(find.text('Maisha'), findsOneWidget);
  });
}
