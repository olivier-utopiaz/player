// Widget tests of the main screens (radios, podcasts, full player), with in-memory data.
// Artwork is left empty on purpose: the screens then draw initials instead of loading images.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/models.dart';
import 'package:player/now_playing.dart';
import 'package:player/player.dart';
import 'package:player/podcasts_page.dart';
import 'package:player/radios_page.dart';
import 'package:player/stores.dart';

import 'support/fake_audio.dart';
import 'support/test_env.dart';

late FakeAudioPlatform engine;

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: home,
    );

void main() {
  setUpAll(() {
    // One engine for the whole file: the screens use the app-wide `player`, created once.
    engine = FakeAudioPlatform.install();
  });

  setUp(() async {
    await setUpTestEnv();
    stations.list = [];
    stations.favorites = [];
    podcasts.list = [];
    // The app-wide player is shared by all the tests of this file: start each one from a stopped player.
    player
      ..current = null
      ..queue = []
      ..queueIndex = 0
      ..isPlaying = false
      ..isLoading = false
      ..error = null;
  });

  group('Radios screen', () {
    testWidgets('shows the empty state when there is no radio station yet', (tester) async {
      await tester.pumpWidget(_app(const RadiosPage()));
      expect(find.text(tr.noRadiosYet), findsOneWidget);
    });

    testWidgets('shows the favorites section above the stations', (tester) async {
      stations.list = [
        Station(title: 'Jazz Radio', url: 'https://jazz.example/live'),
        Station(title: 'News Radio', url: 'https://news.example/live'),
      ];
      stations.favorites = ['https://news.example/live'];
      await tester.pumpWidget(_app(const RadiosPage()));

      expect(find.text(tr.favorites), findsOneWidget);
      // The favorite appears twice: as a card in Favorites and in the list.
      expect(find.text('News Radio'), findsNWidgets(2));
      expect(find.text('Jazz Radio'), findsOneWidget);
      expect(tester.getTopLeft(find.text(tr.favorites)).dy, lessThan(tester.getTopLeft(find.text('Jazz Radio')).dy));
    });

    testWidgets('shows the own additions before the other groups, below the favorites', (tester) async {
      stations.list = [
        Station(title: 'Jazz Radio', url: 'https://jazz.example/live', group: 'Jazz'),
        Station(title: 'My Radio', url: 'https://mine.example/live', group: 'Mes ajouts'),
      ];
      stations.favorites = ['https://jazz.example/live'];
      await tester.pumpWidget(_app(const RadiosPage()));

      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top(tr.favorites), lessThan(top(tr.dataMyAdditions)));
      expect(top(tr.dataMyAdditions), lessThan(top('Jazz')));
    });

    testWidgets('tapping a station starts playing it', (tester) async {
      stations.list = [Station(title: 'Jazz Radio', url: 'https://jazz.example/live')];
      await tester.pumpWidget(_app(const RadiosPage()));

      await tester.runAsync(() async {
        await tester.tap(find.text('Jazz Radio'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(player.current?.id, 'https://jazz.example/live');
      expect(engine.last.loads.last, ['https://jazz.example/live']);
      await tester.runAsync(player.stop);
    });
  });

  group('Podcasts screen', () {
    testWidgets('shows the empty state when there is no podcast yet', (tester) async {
      await tester.pumpWidget(_app(const PodcastsPage()));
      expect(find.text(tr.noPodcastsYet), findsOneWidget);
    });

    testWidgets('an episode started earlier appears under Resume with its time left', (tester) async {
      final started = Episode(title: 'Half heard', audioUrl: 'https://example.com/half.mp3', podcastTitle: 'Show', date: DateTime.now());
      podcasts.list = [Podcast(title: 'Show', feedUrl: 'https://example.com/feed', episodes: [started])..loaded = true];
      EpisodeProgress.save(started.audioUrl, const Duration(minutes: 20), const Duration(minutes: 60));
      await tester.pumpWidget(_app(const PodcastsPage()));

      expect(find.text(tr.resume), findsOneWidget);
      expect(find.text('Half heard'), findsOneWidget);
      expect(find.text('▶ ${tr.timeLeft(shortDuration(const Duration(minutes: 40)))}'), findsOneWidget);
    });
  });

  group('Full player', () {
    testWidgets('invites to choose something when nothing is playing', (tester) async {
      await tester.pumpWidget(_app(const NowPlayingPage()));
      expect(find.text(tr.chooseSomething), findsOneWidget);
    });

    testWidgets('shows the title and podcast of the current episode', (tester) async {
      player.current = Media.episode(Episode(title: 'Restored episode', audioUrl: 'https://example.com/restored.mp3', podcastTitle: 'My Show',
          duration: const Duration(minutes: 30)));
      await tester.pumpWidget(_app(const NowPlayingPage()));
      expect(find.text('Restored episode'), findsWidgets);
      expect(find.text('My Show'), findsWidgets);
    });
  });
}
