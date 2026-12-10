// Radio playlists: XSPF (format shared with Player for Mac and VLC) and M3U imports.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/models.dart';

void main() {
  group('XSPF', () {
    test('parseXspf splits the "group · genre" annotation into group and style', () {
      const xspf = '''<?xml version="1.0" encoding="UTF-8"?>
<playlist xmlns="http://xspf.org/ns/0/" version="1"><trackList>
  <track><location>https://fip.example/live</location><title>FIP</title><annotation>France · Eclectic</annotation></track>
</trackList></playlist>''';
      final s = Playlists.parseXspf(xspf).single;
      expect(s.group, 'France');
      expect(s.style, 'Eclectic');
      expect(s.subtitle, 'France · Eclectic');
    });

    test('parseXspf puts a station without annotation in the "Radios" group', () {
      const xspf = '<playlist><trackList><track><location>https://a.example/live</location><title>A</title></track></trackList></playlist>';
      final s = Playlists.parseXspf(xspf).single;
      expect(s.group, 'Radios');
      expect(s.style, '');
    });

    test('parseXspf ignores tracks without a location or a title', () {
      const xspf = '''<playlist><trackList>
  <track><title>No link</title></track>
  <track><location>https://b.example/live</location></track>
  <track><location>https://c.example/live</location><title>C</title></track>
</trackList></playlist>''';
      expect(Playlists.parseXspf(xspf).map((s) => s.title), ['C']);
    });

    test('parseXspf returns an empty list for malformed XML', () {
      expect(Playlists.parseXspf('<playlist><trackList><track>'), isEmpty);
    });

    test('writeXspf output is read back identically by parseXspf, special characters included', () {
      final original = [
        Station(title: 'Rock & "Roll"', url: 'https://r.example/live?x=1&y=2', group: 'Angleterre', style: 'Soul', image: 'https://r.example/logo.png'),
        Station(title: "L'autre <radio>", url: 'https://o.example/live', group: 'Radios'),
      ];
      final text = Playlists.writeXspf(original, 'Mes radios');
      final back = Playlists.parseXspf(text);
      expect(back.map((s) => [s.title, s.url, s.group, s.style, s.image]),
          original.map((s) => [s.title, s.url, s.group, s.style, s.hasLogo ? s.image : '']));
      expect(Playlists.xspfTitle(text), 'Mes radios');
    });
  });

  group('M3U', () {
    test('parseM3u reads the #EXTINF title, logo and "group / genre"', () {
      const m3u = '#EXTM3U\n#EXTINF:-1 tvg-logo="https://l.example/logo.png" group-title="Jazz / Bebop",Jazz Radio\nhttps://j.example/live\n';
      final s = Playlists.parseM3u(m3u).single;
      expect(s.title, 'Jazz Radio');
      expect(s.url, 'https://j.example/live');
      expect(s.image, 'https://l.example/logo.png');
      expect(s.group, 'Jazz');
      expect(s.style, 'Bebop');
    });

    test('parseM3u uses the link as title when #EXTINF is missing', () {
      final s = Playlists.parseM3u('https://plain.example/stream\n').single;
      expect(s.title, 'https://plain.example/stream');
      expect(s.group, 'Importées');
    });

    test('parseM3u applies #EXTGRP to the following stations', () {
      const m3u = '#EXTGRP:News\n#EXTINF:-1,One\nhttps://1.example\n#EXTINF:-1,Two\nhttps://2.example\n';
      expect(Playlists.parseM3u(m3u).map((s) => s.group), ['News', 'News']);
    });

    test('parseM3u ignores comments and lines that are not links', () {
      const m3u = '#EXTM3U\n# a comment\nnot a link\n\nhttps://ok.example/live\n';
      expect(Playlists.parseM3u(m3u).map((s) => s.url), ['https://ok.example/live']);
    });
  });

  group('Station', () {
    test('cleanTitle removes the technical "(AAC 192k)" mention', () {
      expect(Station(title: 'FIP Jazz (AAC 192k)', url: 'x').cleanTitle, 'FIP Jazz');
    });

    test('initials takes the first letter of the first two words', () {
      expect(Station(title: 'radio nova paris', url: 'x').initials, 'RN');
    });
  });
}
