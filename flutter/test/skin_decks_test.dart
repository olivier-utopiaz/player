// Retro 2000 and Hi-fi 80: the full player is a front panel of its own. It must fit every window,
// from the smallest phone to a large screen, and its keys and playlist must work.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/lyrics.dart';
import 'package:player/models.dart';
import 'package:player/now_playing.dart';
import 'package:player/player.dart';
import 'package:player/skin_decks.dart';
import 'package:player/stores.dart';
import 'package:player/themes.dart';

import 'support/fake_audio.dart';
import 'support/test_env.dart';

const _titles = ['Harbour Lights', 'A Very Long Title That Has To Scroll On The Small Green Display', 'Night Bus', 'Paper Moon'];

Future<void> _open(WidgetTester tester, PlayerSkin skin, Size size, {double textScale = 1}) async {
  themeSettings.skin = skin;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
    home: const NowPlayingPage(),
  ));
  await tester.pump(const Duration(milliseconds: 100));
}

void _album() {
  player.queue = [
    for (final t in _titles)
      Media(id: t, kind: MediaKind.track, title: t, subtitle: 'The Lanterns', url: 'https://example.com/$t.flac', duration: const Duration(minutes: 4, seconds: 12)),
  ];
  player.queueIndex = 1;
  player.current = player.queue[1];
}

void _radio() {
  stations.list = [
    for (var i = 0; i < 40; i++) Station(title: 'Station $i (AAC 192k)', url: 'https://example.com/$i', group: 'Test', style: '', image: ''),
  ];
  player.queue = [];
  player.current = Media.radio(stations.list[30]);
}

void main() {
  setUp(() async {
    await setUpTestEnv();
    FakeAudioPlatform.install();
    addTearDown(() {
      themeSettings.skin = PlayerSkin.standard;
      lyricsModel.visible.value = false;
      player.current = null;
      player.queue = [];
      stations.list = [];
    });
  });

  for (final skin in const [PlayerSkin.retro, PlayerSkin.hifi]) {
    for (final size in const [Size(320, 568), Size(360, 640), Size(411, 891), Size(380, 520), Size(800, 1200), Size(720, 520), Size(770, 698), Size(1280, 720), Size(1920, 1080)]) {
      testWidgets('${skin.name} fits a ${size.width.round()} x ${size.height.round()} window', (tester) async {
        for (final media in [_album, _radio]) {
          media();
          await _open(tester, skin, size);
          expect(tester.takeException(), isNull);
          expect(find.byType(SkinDeck), findsOneWidget);
          expect(find.byTooltip(tr.listen), findsOneWidget);
        }
        _album();
        await _open(tester, skin, size, textScale: 2);
        expect(tester.takeException(), isNull, reason: 'very large text');
      });
    }
  }

  testWidgets('a line of the Retro 2000 playlist plays its track', (tester) async {
    _album();
    await _open(tester, PlayerSkin.retro, const Size(411, 891));
    await tester.tap(find.text('3. Night Bus'));
    await tester.pump();
    expect(player.queueIndex, 2);
    expect(player.current?.title, 'Night Bus');
    // Lets the watch on a stream that does not start run out.
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('on the radio, the playlist shows the stations, at the one being played', (tester) async {
    _radio();
    await _open(tester, PlayerSkin.retro, const Size(411, 891));
    await tester.pump();
    expect(find.text('31. Station 30'), findsOneWidget);
    expect(find.text('1. Station 0'), findsNothing);
  });

  testWidgets('the ••• menu can be reached on the narrowest phone', (tester) async {
    _radio();
    await _open(tester, PlayerSkin.hifi, const Size(320, 568));
    // The panel scrolls on a screen this short.
    await tester.ensureVisible(find.byTooltip(tr.moreOptions));
    await tester.pump();
    await tester.tap(find.byTooltip(tr.moreOptions));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PopupMenuItem<String>), findsWidgets);
  });

  testWidgets('a long title scrolls by its whole width', (tester) async {
    _album();
    await _open(tester, PlayerSkin.retro, const Size(411, 891));
    final texts = find.textContaining('A Very Long Title That Has To Scroll On The Small Green Display — ');
    final start = tester.getTopLeft(texts.first).dx;
    final second = tester.getTopLeft(texts.at(1)).dx;
    // Just before the end of a turn, the second copy is where the first one started.
    final turn = (second - start) / 32 * 1000;
    await tester.pump(Duration(milliseconds: turn.floor() - 150));
    expect(tester.getTopLeft(texts.at(1)).dx, closeTo(start, 12));
  });

  testWidgets('the lyrics take the place of the playlist', (tester) async {
    _album();
    lyricsModel.visible.value = true;
    await _open(tester, PlayerSkin.retro, const Size(411, 891));
    expect(find.byType(LyricsView), findsOneWidget);
    expect(find.text('3. Night Bus'), findsNothing);
  });

  test('the needles stay on the dial', () {
    for (var t = 0.0; t < 60; t += 0.1) {
      expect(VuPainter.level(t, 0), inInclusiveRange(0, 1));
      expect(VuPainter.level(t, 1), inInclusiveRange(0, 1));
    }
  });
}
