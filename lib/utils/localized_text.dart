import 'package:flutter/widgets.dart';

import '../services/locale_controller.dart';

/// Admin-entered content (category groups, categories, packages) is typed in
/// one language into a base field (e.g. `name`) and may carry optional
/// translations next to it (e.g. `nameI18n: {sw?, en?, fr?}`), written by the
/// Vue admin. These helpers pick the translation for the current UI language
/// and fall back to the base field.
///
/// Anything that isn't a usable translation — missing/non-map value, missing
/// key, non-string value, blank/whitespace-only string, unsupported language
/// code — is treated as "no translation".

/// Cleans a raw Firestore `*I18n` value into `{languageCode: text}`, keeping
/// only supported language codes with non-blank string values.
Map<String, String> parseI18n(Object? raw) {
  if (raw is! Map) return const {};
  final result = <String, String>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key is! String || value is! String) continue;
    if (!LocaleController.supportedLanguageCodes.contains(key)) continue;
    if (value.trim().isEmpty) continue;
    result[key] = value;
  }
  return result;
}

/// The translation of [i18n] for [languageCode] (default: the app's current
/// UI language), or [fallback] when there's no usable translation.
/// [i18n] may be a raw Firestore value or an already-parsed map.
String localizedText(Object? i18n, String fallback, {String? languageCode}) {
  final code = languageCode ?? LocaleController.instance.locale.languageCode;
  if (i18n is! Map) return fallback;
  final value = i18n[code];
  if (value is! String || value.trim().isEmpty) return fallback;
  if (!LocaleController.supportedLanguageCodes.contains(code)) return fallback;
  return value;
}

/// Case-insensitive "contains" match of [query] against the base text and
/// every translation, so a user can find e.g. a category by its Swahili name
/// while the UI is in English.
bool matchesLocalizedQuery(String base, Object? i18n, String query) {
  final q = query.trim().toLowerCase();
  if (base.toLowerCase().contains(q)) return true;
  return parseI18n(i18n).values.any((t) => t.toLowerCase().contains(q));
}

extension ContentLanguage on BuildContext {
  /// Language code to localize admin content with in a build method. Also
  /// registers a dependency on the app's Localizations, so the widget
  /// rebuilds on a language switch even when nothing else in it is
  /// localized. Falls back to LocaleController outside a MaterialApp.
  String get contentLanguageCode =>
      Localizations.maybeLocaleOf(this)?.languageCode ??
      LocaleController.instance.locale.languageCode;
}
