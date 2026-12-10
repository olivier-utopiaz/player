// Shared setup for the tests: in-memory preferences, a temporary data folder and a fixed language,
// so every test is hermetic (no real user data, no network, same texts on every machine).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/stores.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Resets the globals that the app reads (`prefs`, `dataFolder`, language) before a test.
///
/// [values] are the preferences stored "before launch", as SharedPreferences keys.
///
/// Not reset: EpisodeProgress keeps a private in-memory cache for the whole test file, which the
/// app offers no way to clear. Tests that use it must give each episode its own id.
Future<void> setUpTestEnv([Map<String, Object> values = const {}]) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(values);
  prefs = await SharedPreferences.getInstance();
  final folder = Directory.systemTemp.createTempSync('player_test_');
  dataFolder = folder;
  addTearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
  // English everywhere, whatever the language of the machine running the tests.
  appLanguage.value = AppLanguage.en;
  Intl.defaultLocale = 'en';
}
