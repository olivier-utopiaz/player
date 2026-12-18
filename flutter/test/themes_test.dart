// Player themes: every theme draws without error, and the Pocket theme's wheel maps a press or a
// turn to the right action.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/player.dart';
import 'package:player/pocket_player.dart';
import 'package:player/themes.dart';

import 'support/fake_audio.dart';
import 'support/test_env.dart';

void main() {
  setUp(() async {
    await setUpTestEnv();
    FakeAudioPlatform.install();
  });

  group('Pocket wheel', () {
    test('a press is mapped to the part of the wheel under the finger', () {
      expect(PocketGeometry.zoneAt(Offset.zero), PocketZone.center);
      expect(PocketGeometry.zoneAt(const Offset(0, -0.8)), PocketZone.top);
      expect(PocketGeometry.zoneAt(const Offset(0.8, 0)), PocketZone.right);
      expect(PocketGeometry.zoneAt(const Offset(0, 0.8)), PocketZone.bottom);
      expect(PocketGeometry.zoneAt(const Offset(-0.8, 0)), PocketZone.left);
      expect(PocketGeometry.zoneAt(const Offset(0.9, 0.9)), PocketZone.none, reason: 'outside the wheel');
    });

    test('a full clockwise turn raises the volume by 100 %', () {
      expect(PocketGeometry.volumeDelta(2 * math.pi), closeTo(1, 1e-9));
      expect(PocketGeometry.volumeDelta(-math.pi / 2), closeTo(-0.25, 1e-9));
    });
  });

  testWidgets('every theme draws its artwork without error', (tester) async {
    for (final skin in PlayerSkin.values) {
      await tester.pumpWidget(MaterialApp(
        home: Center(child: SkinArtwork(skin: skin, size: 300, playing: true, label: 'Title', child: const ColoredBox(color: Colors.red))),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: skin.name);
      expect(skin.label, isNotEmpty);
      expect(skin.description, isNotEmpty);
    }
  });

  testWidgets('the Pocket player shows the title and names its wheel buttons', (tester) async {
    final media = Media(id: 'https://example.com/a.flac', kind: MediaKind.track, title: 'Song A', subtitle: 'Artist', url: 'https://example.com/a.flac');
    await tester.pumpWidget(MaterialApp(home: Center(child: PocketPlayer(height: 600, media: media))));
    expect(find.text('Song A'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Play|Listen|Pause', caseSensitive: false)), findsWidgets);
  });
}
