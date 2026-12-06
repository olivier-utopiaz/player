// Langue de l'interface : celle du système (français si le système est en français,
// anglais sinon), ou celle choisie dans les Réglages.
//
// Textes : lib/l10n/app_fr.arb (modèle) et app_en.arb, compilés par `flutter gen-l10n`.
// Dans le code : `tr.nomDuTexte` (marche partout, même hors des widgets).
// Les données enregistrées (groupes, thématiques…) restent en français : `trData(valeur)` à l'affichage.

import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_localizations.dart';

export 'package:intl/intl.dart' show DateFormat, NumberFormat;

export 'app_localizations.dart';

/// Choix possibles dans les Réglages.
enum AppLanguage { system, fr, en }

const _key = 'language';

/// Langue choisie (system = suivre le système). Les écrans se reconstruisent quand elle change.
final appLanguage = ValueNotifier<AppLanguage>(AppLanguage.system);

/// À appeler au démarrage, avant le premier texte affiché.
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

/// Langue affichée : français ou anglais.
Locale get appLocale => switch (appLanguage.value) {
      AppLanguage.fr => const Locale('fr'),
      AppLanguage.en => const Locale('en'),
      AppLanguage.system => Locale(PlatformDispatcher.instance.locale.languageCode == 'fr' ? 'fr' : 'en'),
    };

AppLocalizations? _cache;

/// Textes de l'interface dans la langue affichée.
AppLocalizations get tr {
  final l = appLocale;
  final c = _cache;
  if (c != null && c.localeName == l.languageCode) return c;
  return _cache = lookupAppLocalizations(l);
}

/// Traduit à l'affichage une valeur enregistrée en français (groupes de radios, thématiques de podcasts).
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
