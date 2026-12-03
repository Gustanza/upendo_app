import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upendo_app/l10n/app_localizations.dart';
import 'package:upendo_app/views/category_posts_screen.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final sw = lookupAppLocalizations(const Locale('sw'));

  test('no "0 topics found" while loading or above the load-error state', () {
    expect(topicsFoundLabel(en, isLoading: true, loadError: null, count: 0), isNull);
    expect(
        topicsFoundLabel(en,
            isLoading: false, loadError: Exception('offline'), count: 0),
        isNull);
    expect(
        topicsFoundLabel(sw,
            isLoading: false, loadError: Exception('offline'), count: 0),
        isNull);
  });

  test('the real count once the posts loaded', () {
    expect(topicsFoundLabel(en, isLoading: false, loadError: null, count: 3),
        en.topicsFound(3));
    expect(topicsFoundLabel(en, isLoading: false, loadError: null, count: 0),
        en.topicsFound(0));
  });
}
