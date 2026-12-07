// Interface language: the system's (French if the system is in French,
// English otherwise), or the one chosen in the Settings.
//
// Texts: lib/l10n/app_fr.arb (template) and app_en.arb, compiled by `flutter gen-l10n`.
// In the code: `tr.textName` (works everywhere, even outside widgets).
// Saved data (groups, topics…) stays in French: `trData(value)` when displayed.

import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_localizations.dart';

export 'package:intl/intl.dart' show DateFormat, NumberFormat;

export 'app_localizations.dart';

/// Choices available in the Settings.
enum AppLanguage { system, fr, en }

const _key = 'language';

/// Chosen language (system = follow the system). The screens rebuild when it changes.
final appLanguage = ValueNotifier<AppLanguage>(AppLanguage.system);

/// Call at startup, before the first text is displayed.
Future<void> loadLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  appLanguage.value = AppLanguage.values.where((l) => l.name == prefs.getString(_key)).firstOrNull ?? AppLanguage.system;
  await initializeDateFormatting();
  Intl.defaultLocale = appLocale.languageCode;
  appLanguage.addListener(() => Intl.defaultLocale = appLocale.languageCode);
}

Future<void> setLanguage(AppLanguage l) async {
  final prefs = await SharedPreferences.getInstance();
  if (l == AppLanguage.system) {
    await prefs.remove(_key);
  } else {
    await prefs.setString(_key, l.name);
  }
  appLanguage.value = l;
}

/// Displayed language: French or English.
Locale get appLocale => switch (appLanguage.value) {
      AppLanguage.fr => const Locale('fr'),
      AppLanguage.en => const Locale('en'),
      AppLanguage.system => Locale(PlatformDispatcher.instance.locale.languageCode == 'fr' ? 'fr' : 'en'),
    };

AppLocalizations? _cache;

/// Interface texts in the displayed language.
AppLocalizations get tr {
  final l = appLocale;
  final c = _cache;
  if (c != null && c.localeName == l.languageCode) return c;
  return _cache = lookupAppLocalizations(l);
}

/// Translates, when displayed, a value saved in French (radio groups, podcast topics).
String trData(String stored) => switch (stored) {
      'Radios' => tr.dataRadios,
      'Mes ajouts' => tr.dataMyAdditions,
      'Importées' => tr.dataImported,
      'Autres' => tr.dataOthers,
      'Arts' => tr.themeArts,
      'Économie' => tr.themeBusiness,
      'Humour' => tr.themeComedy,
      'Éducation' => tr.themeEducation,
      'Fiction' => tr.themeFiction,
      'Politique' => tr.themeGovernment,
      'Santé et forme' => tr.themeHealth,
      'Histoire' => tr.themeHistory,
      'Enfants et famille' => tr.themeKids,
      'Loisirs' => tr.themeLeisure,
      'Musique' => tr.themeMusic,
      'Actualités' => tr.themeNews,
      'Religion et spiritualité' => tr.themeReligion,
      'Sciences' => tr.themeScience,
      'Société et culture' => tr.themeSociety,
      'Culture' => tr.themeCulture,
      'Sport' => tr.themeSports,
      'Tech' => tr.themeTechnology,
      'Faits divers' => tr.themeTrueCrime,
      'Cinéma et séries' => tr.themeTvFilm,
      'Jeux vidéo' => tr.themeVideoGames,
      _ => stored,
    };
