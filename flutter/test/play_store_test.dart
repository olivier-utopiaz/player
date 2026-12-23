// What the Google Play build leaves out. The CI runs this file twice: as is, and with
// --dart-define=PLAY_STORE=true.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/for_you.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/play_store.dart';
import 'package:player/stores.dart';
import 'package:player/themes.dart';
import 'package:player/ui.dart';

import 'support/fake_audio.dart';
import 'support/test_env.dart';

void main() {
  final kept = playStore ? findsNothing : findsOneWidget;

  setUp(() async {
    await setUpTestEnv();
    FakeAudioPlatform.install();
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    // Tall enough for the lazy lists to build every row.
    tester.view.physicalSize = const Size(1000, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: page,
    ));
    await tester.pump();
  }

  test('the Pocket theme is not offered on Google Play, even when it was chosen before', () async {
    expect(PlayerSkin.available.contains(PlayerSkin.pocket), !playStore);
    await prefs.setString('skin', 'pocket');
    themeSettings.load();
    expect(themeSettings.skin, playStore ? PlayerSkin.standard : PlayerSkin.pocket);
    themeSettings.skin = PlayerSkin.standard;
  });

  testWidgets('the settings have no Ko-fi link on Google Play', (tester) async {
    await show(tester, const SettingsPage());
    expect(find.text(tr.githubProject), findsOneWidget);
    expect(find.text(tr.supportOnKofi), kept);
    expect(find.text(tr.supportHelp), kept);
  });

  testWidgets('recording is not offered on Google Play', (tester) async {
    await show(tester, const ForYouPage());
    expect(find.text(tr.recordings), kept);
    await show(tester, const CopyrightPage());
    expect(find.text(tr.copyrightNoContent), findsOneWidget);
    expect(find.text(tr.copyrightRecording), kept);
  });
}
