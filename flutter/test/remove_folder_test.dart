// Removing a music folder: from the Albums tab whatever the folder holds, and without touching the files.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/albums_page.dart';
import 'package:player/folders.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/music_sources.dart';
import 'package:player/stores.dart';

import 'support/fake_audio.dart';
import 'support/test_env.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: home,
    );

void main() {
  late Directory music;

  setUpAll(FakeAudioPlatform.install);

  setUp(() async {
    await setUpTestEnv();
    for (final r in [...folders.roots]) {
      folders.remove(r);
    }
    music = Directory('${dataFolder.path}/Music')..createSync();
  });

  /// Opens the Albums menu and chooses "Remove a folder…".
  Future<void> chooseRemove(WidgetTester tester) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.removeFolder));
    await tester.pumpAndSettle();
  }

  testWidgets('a folder can be removed from the Albums menu, after confirmation', (tester) async {
    Directory('${music.path}/Jazz').createSync();
    await tester.runAsync(() async {
      await folders.addRoot(music.path);
      await folders.list(music.path);
    });
    await tester.pumpWidget(_app(const AlbumsPage()));

    await chooseRemove(tester);
    expect(find.text(tr.removeFolderQuestion('Music')), findsOneWidget);
    await tester.tap(find.text(tr.cancel));
    await tester.pumpAndSettle();
    expect(folders.roots, [music.path]);

    await chooseRemove(tester);
    await tester.tap(find.text(tr.remove));
    await tester.pumpAndSettle();
    expect(folders.roots, isEmpty);
    expect(prefs.getStringList('music-folders'), isEmpty);
    expect(find.text(tr.addMusicFolder), findsOneWidget);
    expect(Directory('${music.path}/Jazz').existsSync(), isTrue);
  });

  testWidgets('the menu is there for a folder that holds tracks itself, even on a phone', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    File('${music.path}/01 - Song.mp3').createSync();
    await tester.runAsync(() async {
      await folders.addRoot(music.path);
      await folders.list(music.path);
    });
    await tester.pumpWidget(_app(const AlbumsPage()));
    await tester.pump();
    expect(find.text('Song'), findsOneWidget);
    expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Lets the spaced-out lookup of the album credits finish.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the menu is there while a folder is still loading', (tester) async {
    await tester.runAsync(() => folders.addRoot(music.path));
    await tester.pumpWidget(_app(const AlbumsPage()));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(PopupMenuButton<String>), findsOneWidget);
  });

  testWidgets('with several folders, the menu opens the list of sources', (tester) async {
    final other = Directory('${dataFolder.path}/Music 2')..createSync();
    await tester.runAsync(() async {
      for (final d in [music, other]) {
        await folders.addRoot(d.path);
        await folders.list(d.path);
      }
    });
    await tester.pumpWidget(_app(const AlbumsPage()));
    await chooseRemove(tester);
    expect(find.byType(MusicSourcesPage), findsOneWidget);

    await tester.tap(find.byTooltip(tr.remove).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, tr.remove));
    await tester.pumpAndSettle();
    expect(folders.roots, [other.path]);
    // "Music 2" starts with "Music": its contents must not be forgotten along with it.
    expect(folders.cached(music.path), isNull);
    expect(folders.cached(other.path), isNotNull);
  });

  testWidgets('right-clicking one of several folders offers to remove it', (tester) async {
    final other = Directory('${dataFolder.path}/Other')..createSync();
    folders.covers.addAll({music.path: '', other.path: ''});
    await tester.runAsync(() async {
      await folders.addRoot(music.path);
      await folders.addRoot(other.path);
    });
    await tester.pumpWidget(_app(const AlbumsPage()));
    await tester.tap(find.byType(FolderTile).first, buttons: 2);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.remove));
    await tester.pumpAndSettle();
    expect(find.text(tr.removeFolderQuestion('Music')), findsOneWidget);
  });
}
