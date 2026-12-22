// The record crate (Android phones): finding every album of the music folders, order of the records,
// motion, and what a tap does.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/album_crate.dart';
import 'package:player/albums_page.dart';
import 'package:player/crate_page.dart';
import 'package:player/folders.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/now_playing.dart';
import 'package:player/player.dart';
import 'package:player/stores.dart';
import 'package:player/themes.dart';

import 'support/fake_audio.dart';
import 'support/test_env.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: home,
    );

CrateAlbum _album(String title, [String artist = '', Future<List<Media>> Function()? tracks]) => CrateAlbum(
      id: '$artist/$title',
      title: title,
      artist: artist,
      artwork: () => null,
      tracks: tracks ?? () async => [],
      page: () => Scaffold(body: Text('Page of $title')),
    );

Media _track(String title) => Media(id: title, kind: MediaKind.track, title: title, subtitle: 'Artist · Album', url: '/music/$title.mp3');

/// Genre › Artist › Album, plus an album in two discs.
String _library() {
  final root = Directory('${dataFolder.path}/Music');
  for (final track in [
    'Rock/Zebra/First/01 - One.mp3',
    'Rock/Zebra/First/02 - Two.mp3',
    'Jazz/Éloi/Blue/CD 1/01 - A.flac',
    'Jazz/Éloi/Blue/CD 2/01 - B.flac',
    'Jazz/Empty/notes.txt',
  ]) {
    File('${root.path}/$track').createSync(recursive: true);
  }
  return root.path;
}

void main() {
  setUpAll(FakeAudioPlatform.install);

  setUp(() async {
    await setUpTestEnv({'crate-guide-seen': true});
    folders
      ..roots = []
      ..albums = []
      ..coverOverrides = {};
    folders.covers.clear();
    player
      ..leaveTurntable()
      ..current = null
      ..queue = []
      ..isPlaying = false
      ..isLoading = false;
  });

  group('Every album of the folders', () {
    test('is found whatever its depth, with its artist and genre', () async {
      folders.roots = [_library()];
      await folders.scanAlbums();
      expect({for (final a in folders.albums) '${a.genre}/${a.artist}/${a.title}': a.tracks.length},
          {'Rock/Zebra/First': 2, 'Jazz/Éloi/Blue (CD 1)': 1, 'Jazz/Éloi/Blue (CD 2)': 1});
      expect(folders.scanning, isFalse);
    });

    test('stays in the crate when its folder cannot be read any more, not when it was removed from the folder', () async {
      final root = _library();
      folders.roots = [root];
      await folders.scanAlbums();
      Directory('$root/Rock').deleteSync(recursive: true);
      await folders.scanAlbums();
      expect(folders.albums, hasLength(2));

      // SD card taken out, then Player started again.
      Directory(root).renameSync('$root-out');
      folders.albums = [];
      await folders.scanAlbums();
      expect(folders.albums, hasLength(2));
    });

    test('shows up when its folder is added while the crate is in use', () async {
      folders.roots = [_library()];
      await folders.scanAlbums();
      File('${dataFolder.path}/More/Folk/Ana/Songs/01 - One.mp3').createSync(recursive: true);
      await folders.addRoot('${dataFolder.path}/More');
      while (folders.scanning) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(folders.albums.map((a) => a.title), contains('Songs'));
    });

    test('is played with its current cover', () async {
      final root = _library();
      folders.roots = [root];
      await folders.scanAlbums();
      final album = folders.albums.firstWhere((a) => a.title == 'First');
      folders.setCoverOverride(album.path, '/covers/new.jpg');
      expect(folders.items(album, cover: folders.albumCover(album)).first.artwork, '/covers/new.jpg');
    });

    test('leaves the crate with its folder, even during a search', () async {
      final root = _library();
      folders.roots = [root];
      await folders.scanAlbums();
      final search = folders.scanAlbums();
      folders.remove(root);
      await search;
      while (folders.scanning) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(folders.albums, isEmpty);
    });
  });

  test('records are sorted by artist then title, signs first, accents ignored', () {
    final records = [_album('B', 'Zebra'), _album('Études', 'Éloi'), _album('A', 'Zebra'), _album('Alone'), _album('1999', '2Pac'), _album('X', 'Œuvre')]
      ..sort(CrateAlbum.compare);
    expect([for (final r in records) '${r.letter} ${r.title}'], ['# 1999', 'A Alone', 'E Études', 'O X', 'Z A', 'Z B']);
  });

  testWidgets('a flick goes to a whole record and stops at the ends', (tester) async {
    final motion = CrateMotion(tester);
    motion.drag(1.4, 10);
    motion.release(8, 10, animated: true);
    await tester.pumpAndSettle();
    expect(motion.position, 3);
    motion.go(50, 10, animated: true);
    // Straight to the last ones, not through the whole crate.
    expect(motion.position, 3);
    await tester.pumpAndSettle();
    expect(motion.position, 9);
    motion.drag(4, 10);
    expect(motion.position, lessThan(10.5));
    motion.release(0, 10, animated: false);
    expect(motion.position, 9);
    motion.dispose();
  });

  group('Crate', () {
    /// Middle of the front sleeve on the test screen.
    Offset front(WidgetTester tester) {
      final size = tester.getSize(find.byType(AlbumCrate));
      final layout = CrateLayout(size, 0);
      return Offset(size.width / 2, layout.focusY - 110 * layout.scale);
    }

    void phone(WidgetTester tester) {
      tester.view.physicalSize = const Size(411, 891);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('sliding a finger down brings the next record', (tester) async {
      phone(tester);
      await tester.pumpWidget(_app(Scaffold(body: AlbumCrate(albums: [_album('One'), _album('Two'), _album('Three')]))));
      expect(find.text('One'), findsOneWidget);
      await tester.dragFrom(front(tester), const Offset(0, 110));
      await tester.pumpAndSettle();
      expect(find.text('Three'), findsOneWidget);
      expect(find.text(tr.recordPosition(2, 3)), findsOneWidget);
    });

    testWidgets('new albums do not change the record in front', (tester) async {
      phone(tester);
      await tester.pumpWidget(_app(Scaffold(body: AlbumCrate(albums: [_album('Blue')]))));
      await tester.pumpWidget(_app(Scaffold(body: AlbumCrate(albums: [_album('Blue'), _album('Alone')]))));
      await tester.pumpAndSettle();
      expect(find.text('Blue'), findsOneWidget);
      expect(find.text(tr.recordPosition(2, 2)), findsOneWidget);
    });

    testWidgets('a shorter list during a flick never leaves the crate empty', (tester) async {
      phone(tester);
      await tester.pumpWidget(_app(Scaffold(body: AlbumCrate(albums: [for (var i = 0; i < 9; i++) _album('Album $i')]))));
      await tester.flingFrom(front(tester), const Offset(0, 60), 3000);
      await tester.pumpWidget(_app(Scaffold(body: AlbumCrate(albums: [_album('Album 0'), _album('Album 1')]))));
      await tester.pumpAndSettle();
      expect(find.text(tr.recordPosition(2, 2)), findsOneWidget);
      expect(find.byKey(const ValueKey('sleeve /Album 1')), findsOneWidget);
    });

    testWidgets('tapping the front sleeve puts the record on the turntable, whatever the theme', (tester) async {
      phone(tester);
      themeSettings.setSkin(PlayerSkin.neon);
      await tester.pumpWidget(_app(Scaffold(body: AlbumCrate(albums: [_album('One', '', () async => [_track('First'), _track('Second')])]))));
      await tester.tapAt(front(tester));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(NowPlayingPage), findsOneWidget);
      expect(player.queue.map((m) => m.title), ['First', 'Second']);
      expect(player.onTurntable, isTrue);
      expect(player.recordLanding, isFalse);
      expect(find.byType(TurntableDesk), findsOneWidget);
      expect(themeSettings.skin, PlayerSkin.neon);

      // Anything else started goes back to the chosen theme.
      await tester.runAsync(() => player.playQueue([_track('Other')]));
      expect(player.onTurntable, isFalse);
      await tester.runAsync(player.stop);
      await tester.pump(const Duration(seconds: 20));
    });

    testWidgets('an album whose tracks cannot be read says so and goes back in the crate', (tester) async {
      phone(tester);
      await tester.pumpWidget(_app(Scaffold(body: AlbumCrate(albums: [_album('One')]))));
      await tester.tapAt(front(tester));
      await tester.pumpAndSettle();
      expect(find.text(tr.tracksUnavailable), findsOneWidget);
      expect(find.byType(NowPlayingPage), findsNothing);
      expect(player.current, isNull);
    });
  });

  group('Albums tab', () {
    Future<void> open(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      folders.roots = [_library()];
      await tester.runAsync(() => folders.list(folders.roots.first, refresh: true));
      await tester.pumpWidget(_app(const AlbumsPage()));
      await tester.pump();
    }

    testWidgets('on a phone, invites to the crate, which opens and comes back to the grid', (tester) async {
      await open(tester, const Size(411, 891));
      expect(find.text(tr.newRecordCrate), findsOneWidget);
      await tester.tap(find.text(tr.newRecordCrate));
      await tester.pump();
      // The search reads real folders: its steps need both real time and pumps.
      await tester.runAsync(() async {
        for (var i = 0; i < 200 && (folders.scanning || folders.albums.isEmpty); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(find.byType(AlbumCrate), findsOneWidget);
      expect(find.text('Blue (CD 1)'), findsOneWidget);

      await tester.tap(find.text('Rock'));
      await tester.pumpAndSettle();
      expect(find.text('First'), findsOneWidget);

      await tester.tap(find.text(tr.grid));
      await tester.pumpAndSettle();
      expect(find.byType(AlbumCrate), findsNothing);
      expect(find.text(tr.newRecordCrate), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a genre left alone hides nothing', (tester) async {
      prefs.setString('albums-display', 'crate');
      prefs.setString('crate-genre', 'Rock');
      await open(tester, const Size(411, 891));
      folders.albums = [
        FolderAlbum(path: '/m/a', title: 'With genre', artist: 'A', genre: 'Rock', tracks: ['/m/a/1.mp3']),
        FolderAlbum(path: '/m/b', title: 'Without', artist: 'B', tracks: ['/m/b/1.mp3']),
      ];
      crateSettings.closeInvitation();
      await tester.pump();
      expect(find.textContaining(tr.recordPosition(1, 2)), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('keeps the grid on a phone held sideways', (tester) async {
      prefs.setString('albums-display', 'crate');
      await open(tester, const Size(891, 411));
      expect(find.byType(AlbumCrate), findsNothing);
      expect(find.byType(CrateButton), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('keeps the grid on Windows and Linux', (tester) async {
      prefs.setString('albums-display', 'crate');
      await open(tester, const Size(411, 891));
      expect(find.byType(CrateButton), findsNothing);
      expect(find.byType(FolderTile), findsWidgets);
    }, variant: const TargetPlatformVariant({TargetPlatform.windows, TargetPlatform.linux}));
  });
}
