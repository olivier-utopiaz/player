// Playback engine (PlayerService): resuming a podcast where it was left, the queue and its order.
// The native audio engine is replaced by FakeAudioPlatform: no sound, no network.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/models.dart';
import 'package:player/player.dart';
import 'package:player/stores.dart';

import 'support/fake_audio.dart';
import 'support/test_env.dart';

late FakeAudioPlatform engine;

Episode _episode(String name, {Duration? duration}) => Episode(
    title: 'Episode $name', audioUrl: 'https://example.com/$name.mp3', podcastTitle: 'Show', duration: duration ?? const Duration(minutes: 60));

Media _track(String name) =>
    Media(id: 'https://example.com/$name.flac', kind: MediaKind.track, title: name, subtitle: 'Album', url: 'https://example.com/$name.flac');

/// Lets the asynchronous work started by the player (loading, seeking, events) finish.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

/// Waits until [done] is true (checked every 10 ms, for 5 seconds at most), so that slow CI machines
/// get the time they need without slowing down fast ones.
Future<void> _until(bool Function() done) async {
  final limit = DateTime.now().add(const Duration(seconds: 5));
  while (!done() && DateTime.now().isBefore(limit)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  setUp(() async {
    await setUpTestEnv();
    engine = FakeAudioPlatform.install();
    stations.list = [];
  });

  group('Resume a podcast', () {
    test('restoreLastStation puts back the last episode, paused at its saved position', () {
      final e = _episode('resume');
      prefs.setString('last-episode', jsonEncode(Media.episode(e).toJson()));
      EpisodeProgress.save(e.audioUrl, const Duration(minutes: 25), const Duration(minutes: 60));

      final p = PlayerService()..restoreLastStation();
      expect(p.current?.id, e.audioUrl);
      expect(p.current?.kind, MediaKind.episode);
      expect(p.position.value, const Duration(minutes: 25));
      expect(p.duration.value, const Duration(minutes: 60));
      expect(p.isPlaying, isFalse);
    });

    test('restoreLastStation does not restore an episode that was played to the end', () {
      final e = _episode('finished');
      prefs.setString('last-episode', jsonEncode(Media.episode(e).toJson()));
      EpisodeProgress.markPlayed(e.audioUrl);

      final p = PlayerService()..restoreLastStation();
      expect(p.current, isNull);
    });

    test('restoreLastStation falls back to the last radio station when no episode was playing', () {
      final fip = Station(title: 'FIP', url: 'https://fip.example/live');
      stations.list = [Station(title: 'Other', url: 'https://other.example/live'), fip];
      prefs.setString('last', fip.url);

      final p = PlayerService()..restoreLastStation();
      expect(p.current?.kind, MediaKind.radio);
      expect(p.current?.id, fip.url);
    });

    test('restoreLastStation ignores a corrupted saved episode', () {
      prefs.setString('last-episode', '{not json');
      final p = PlayerService()..restoreLastStation();
      expect(p.current, isNull);
    });

    test('an episode saved with toJson is read back identically by fromJson', () {
      final m = Media.episode(Episode(
          title: 'T', audioUrl: 'https://example.com/t.mp3', podcastTitle: 'Show', artwork: 'https://example.com/t.jpg',
          summary: 'Notes', chaptersUrl: 'https://example.com/t.json', duration: const Duration(seconds: 1234)));
      final back = Media.fromJson(jsonDecode(jsonEncode(m.toJson())))!;
      expect([back.id, back.title, back.subtitle, back.url, back.artwork, back.notes, back.chaptersUrl, back.duration],
          [m.id, m.title, m.subtitle, m.url, m.artwork, m.notes, m.chaptersUrl, m.duration]);
    });

    test('playing an episode started more than 30 seconds in seeks to the saved position', () async {
      final e = _episode('started');
      EpisodeProgress.save(e.audioUrl, const Duration(minutes: 10), const Duration(minutes: 60));

      final p = PlayerService();
      await p.playEpisode(e);
      await _until(() => engine.last.seeks.contains(const Duration(minutes: 10)));
      expect(engine.last.loads.single, [e.audioUrl]);
      expect(engine.last.seeks, contains(const Duration(minutes: 10)));
    });

    test('playing an episode started less than 30 seconds in starts from the beginning', () async {
      final e = _episode('barely');
      EpisodeProgress.save(e.audioUrl, const Duration(seconds: 20), const Duration(minutes: 60));

      final p = PlayerService();
      await p.playEpisode(e);
      await _settle();
      expect(engine.last.seeks.where((s) => s != null && s > Duration.zero), isEmpty);
    });

    test('playing an episode remembers it as the one to reopen on next launch', () async {
      final e = _episode('remembered');
      await PlayerService().playEpisode(e);
      final saved = Media.fromJson(jsonDecode(prefs.getString('last-episode')!));
      expect(saved?.id, e.audioUrl);
    });

    test('pausing saves the current position of the episode', () async {
      final e = _episode('paused');
      final p = PlayerService();
      await p.playEpisode(e);
      await _settle();
      p.position.value = const Duration(minutes: 7);
      await p.pause();
      expect(EpisodeProgress.position(e.audioUrl), const Duration(minutes: 7));
    });
  });

  group('Queue and order', () {
    test('playQueue starts at the requested item and keeps the whole list', () async {
      final items = [for (final n in ['q1', 'q2', 'q3']) Media.episode(_episode(n))];
      final p = PlayerService();
      await p.playQueue(items, 1);
      expect(p.queue.map((m) => m.id), items.map((m) => m.id));
      expect(p.queueIndex, 1);
      expect(p.current?.id, items[1].id);
    });

    test('playQueue ignores a start index outside the list', () async {
      final p = PlayerService();
      await p.playQueue([Media.episode(_episode('only'))], 3);
      expect(p.current, isNull);
      expect(p.queue, isEmpty);
    });

    test('next plays the following item of the queue', () async {
      final items = [for (final n in ['n1', 'n2']) Media.episode(_episode(n))];
      final p = PlayerService();
      await p.playQueue(items);
      await p.next();
      expect(p.queueIndex, 1);
      expect(engine.last.loads.last, [items[1].url]);
    });

    test('previous goes back to the previous item at the start of an item', () async {
      final items = [for (final n in ['p1', 'p2']) Media.episode(_episode(n))];
      final p = PlayerService();
      await p.playQueue(items, 1);
      await p.previous();
      expect(p.queueIndex, 0);
      expect(p.current?.id, items[0].id);
    });

    test('previous restarts the current item when more than 5 seconds have played', () async {
      final items = [for (final n in ['r1', 'r2']) Media.episode(_episode(n))];
      final p = PlayerService();
      await p.playQueue(items, 1);
      await _settle();
      p.position.value = const Duration(seconds: 42);
      await p.previous();
      expect(p.queueIndex, 1);
      expect(engine.last.seeks.last, Duration.zero);
    });

    test('the end of an episode marks it as played and starts the next one', () async {
      final items = [for (final n in ['e1', 'e2']) Media.episode(_episode(n))];
      final p = PlayerService();
      await p.playQueue(items);
      await _settle();
      engine.last.complete();
      await _until(() => p.queueIndex == 1 && engine.last.loads.length == 2);
      expect(EpisodeProgress.isPlayed(items[0].id), isTrue);
      expect(p.queueIndex, 1);
      expect(p.current?.id, items[1].id);
    });

    test('the end of the last episode of the queue stops there', () async {
      final items = [Media.episode(_episode('last'))];
      final p = PlayerService();
      await p.playQueue(items);
      await _settle();
      engine.last.complete();
      await _until(() => !engine.last.playing);
      expect(p.queueIndex, 0);
      expect(engine.last.loads, hasLength(1));
      expect(engine.last.playing, isFalse);
    });

    test('"stop at the end of the episode" pauses instead of starting the next one', () async {
      final items = [for (final n in ['s1', 's2']) Media.episode(_episode(n))];
      final p = PlayerService();
      await p.playQueue(items);
      await _settle();
      p.sleepAtEndOfItem();
      engine.last.complete();
      await _until(() => !p.sleepAtEnd);
      expect(p.queueIndex, 0);
      expect(engine.last.playing, isFalse);
      expect(p.sleepAtEnd, isFalse);
    });

    test('an album is loaded as one gapless list, starting from the chosen track', () async {
      final tracks = [for (final n in ['t1', 't2', 't3']) _track(n)];
      final p = PlayerService();
      await p.playQueue(tracks, 2);
      await _settle();
      expect(engine.last.loads.single, tracks.map((t) => t.url));
      expect(engine.last.loadIndexes.single, 2);
      expect(p.current?.id, tracks[2].id);
    });

    test('playing a radio station empties the queue', () async {
      final p = PlayerService();
      await p.playQueue([for (final n in ['x1', 'x2']) Media.episode(_episode(n))]);
      await p.playStation(Station(title: 'FIP', url: 'https://fip.example/live'));
      expect(p.queue, isEmpty);
      expect(p.current?.kind, MediaKind.radio);
      expect(prefs.getString('last'), 'https://fip.example/live');
    });

    test('next on a radio station plays the following station of the list, wrapping around', () async {
      stations.list = [for (final n in ['one', 'two', 'three']) Station(title: n, url: 'https://$n.example/live')];
      final p = PlayerService();
      await p.playStation(stations.list.last);
      await p.next();
      expect(p.current?.id, 'https://one.example/live');
    });
  });

  group('Live radio paused from the notification', () {
    final fip = Station(title: 'FIP', url: 'https://fip.example/live');
    final limit = PlayerService.livePauseLimit;
    tearDown(() => PlayerService.livePauseLimit = limit);

    Future<PlayerService> pausedOutside() async {
      final p = PlayerService();
      await p.playStation(fip);
      await _until(() => engine.last.playing && p.isPlaying);
      engine.last.pressOutside(play: false);
      await _until(() => !p.isPlaying);
      expect(p.isPlaying, isFalse);
      return p;
    }

    test('starts again at the live point after a long pause', () async {
      PlayerService.livePauseLimit = Duration.zero;
      final p = await pausedOutside();
      engine.last.pressOutside(play: true);
      await _until(() => engine.last.loads.length == 2);
      await _settle();
      expect(engine.last.loads, [[fip.url], [fip.url]]);
      expect(p.isPlaying, isTrue);
    });

    test('goes on without a new connection after a short pause', () async {
      final p = await pausedOutside();
      engine.last.pressOutside(play: true);
      await _until(() => p.isPlaying);
      await _settle();
      expect(engine.last.loads, [[fip.url]]);
      expect(p.isPlaying, isTrue);
    });
  });
}
