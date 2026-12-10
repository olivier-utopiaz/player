// RSS and OPML parsing (podcasts). Feeds are served from memory by a MockClient: no network access.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:player/models.dart';

import 'support/test_env.dart';

const _feedUrl = 'https://example.com/feed.xml';

/// Runs [body] with every package:http call answered by [handler] instead of the network.
Future<T> _offline<T>(Future<T> Function() body, Future<http.Response> Function(http.Request) handler) =>
    http.runWithClient(body, () => MockClient(handler));

Future<Podcast?> _loadFixture({String title = ''}) {
  final xml = File('test/fixtures/feed.xml').readAsStringSync();
  return _offline(
    () => Feeds.load(Podcast(title: title, feedUrl: _feedUrl)),
    (r) async => r.url.toString() == _feedUrl ? http.Response(xml, 200, headers: {'content-type': 'application/rss+xml; charset=utf-8'}) : http.Response('', 404),
  );
}

void main() {
  setUp(() => setUpTestEnv());

  group('OPML', () {
    test('parseOpml reads every outline that has an xmlUrl', () {
      const opml = '''
<opml version="2.0"><body>
  <outline text="Tech">
    <outline type="rss" text="Show A" xmlUrl="https://a.example/feed"/>
    <outline type="rss" title="Show B" xmlUrl="https://b.example/feed"/>
  </outline>
</body></opml>''';
      final list = Feeds.parseOpml(opml);
      expect(list.map((p) => p.title), ['Show A', 'Show B']);
      expect(list.map((p) => p.feedUrl), ['https://a.example/feed', 'https://b.example/feed']);
    });

    test('parseOpml falls back to the feed URL when the outline has no name', () {
      final list = Feeds.parseOpml('<opml><body><outline xmlUrl="https://c.example/feed"/></body></opml>');
      expect(list.single.title, 'https://c.example/feed');
    });

    test('parseOpml returns an empty list for malformed XML', () {
      expect(Feeds.parseOpml('<opml><body><outline'), isEmpty);
    });

    test('writeOpml output is read back identically by parseOpml, special characters included', () {
      final original = [
        Podcast(title: 'Rock & "Roll" <live>', feedUrl: 'https://example.com/feed?a=1&b=2'),
        Podcast(title: "L'Heure du crime", feedUrl: 'https://example.com/crime'),
      ];
      final back = Feeds.parseOpml(Feeds.writeOpml(original));
      expect(back.map((p) => p.title), original.map((p) => p.title));
      expect(back.map((p) => p.feedUrl), original.map((p) => p.feedUrl));
    });
  });

  group('RSS', () {
    test('load reads the channel title, author, artwork and category', () async {
      final p = (await _loadFixture())!;
      expect(p.loaded, isTrue);
      expect(p.title, 'Test Show');
      expect(p.author, 'Test Author');
      expect(p.artwork, 'https://example.com/show.jpg');
      expect(p.category, 'Technology');
    });

    test('load keeps the subscribed title instead of the feed title', () async {
      final p = (await _loadFixture(title: 'My custom name'))!;
      expect(p.title, 'My custom name');
      expect(p.episodes.first.podcastTitle, 'My custom name');
    });

    test('load skips items without an audio enclosure and keeps the feed order', () async {
      final p = (await _loadFixture())!;
      expect(p.episodes.map((e) => e.title), ['Episode 2', 'Episode 1']);
      expect(p.episodes.map((e) => e.audioUrl), ['https://example.com/ep2.mp3', 'https://example.com/ep1.mp3']);
    });

    test('load converts RFC 822 dates with a time zone offset to UTC', () async {
      final p = (await _loadFixture())!;
      expect(p.episodes[0].date, DateTime.utc(2026, 12, 3, 5));
      expect(p.episodes[1].date, DateTime.utc(2026, 12, 2, 18, 30));
    });

    test('load reads itunes:duration both as H:MM:SS and as seconds', () async {
      final p = (await _loadFixture())!;
      expect(p.episodes[0].duration, const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(p.episodes[1].duration, const Duration(seconds: 754));
    });

    test('load turns the HTML description into plain text', () async {
      final p = (await _loadFixture())!;
      expect(p.episodes[0].summary, 'Hello world');
    });

    test('load uses the episode image, or the show image when the episode has none', () async {
      final p = (await _loadFixture())!;
      expect(p.episodes[0].artwork, 'https://example.com/ep2.jpg');
      expect(p.episodes[1].artwork, 'https://example.com/show.jpg');
    });

    test('load reads Podcasting 2.0 chapter links and Podlove chapters', () async {
      final p = (await _loadFixture())!;
      expect(p.episodes[0].chaptersUrl, 'https://example.com/ep2-chapters.json');
      final chapters = p.episodes[1].chapters!;
      expect(chapters.map((c) => c.title), ['Intro', 'Main topic']);
      expect(chapters[1].start, const Duration(minutes: 5, seconds: 30, milliseconds: 500));
      expect(chapters[1].link, 'https://example.com/topic');
    });

    test('load returns null when the server answers with an error', () async {
      final p = await _offline(() => Feeds.load(Podcast(title: '', feedUrl: _feedUrl)), (_) async => http.Response('gone', 410));
      expect(p, isNull);
    });

    test('load returns null when the feed is not valid XML', () async {
      final p = await _offline(() => Feeds.load(Podcast(title: '', feedUrl: _feedUrl)), (_) async => http.Response('<rss><channel>', 200));
      expect(p, isNull);
    });
  });
}
