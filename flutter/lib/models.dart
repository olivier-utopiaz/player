// Models and formats shared with Player for Mac and iPhone:
// XSPF (VLC) and M3U playlists, radio-browser.info directory, RSS feeds and OPML.

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'chapters.dart';
import 'l10n/l10n.dart';
import 'music_info.dart';

class Station {
  Station({required this.title, required this.url, this.group = 'Radios', this.style = '', this.image = ''});

  String title;
  String url;
  String group;
  String style;
  String image;

  /// Name without the technical mention "(AAC 192k)", "(MP3 128k)"…
  String get cleanTitle => title.replaceAll(RegExp(r'\s*\((AAC|MP3)[^)]*\)', caseSensitive: false), '');

  /// "Angleterre · Soul" or "FIP".
  String get subtitle => style.isEmpty ? group : '$group · $style';

  /// Initials for thumbnails without a logo.
  String get initials {
    final words = cleanTitle.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).take(2);
    return words.map((w) => w.substring(0, 1)).join().toUpperCase();
  }

  bool get hasLogo => image.startsWith('http');
}

// MARK: Network

class Net {
  static const _agent = 'Mozilla/5.0 Player/1.0';

  static Future<String?> getText(String url) async {
    try {
      final r = await http.get(Uri.parse(url), headers: {'User-Agent': _agent}).timeout(const Duration(seconds: 15));
      if (r.statusCode >= 400) return null;
      return utf8.decode(r.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  /// Does the URL still respond? (HEAD, without downloading the image)
  static Future<bool> alive(String url) async {
    try {
      final r = await http.head(Uri.parse(url), headers: {'User-Agent': _agent}).timeout(const Duration(seconds: 12));
      return r.statusCode < 400 || r.statusCode == 405;
    } catch (_) {
      return false;
    }
  }

  static Future<dynamic> getJson(String url) async {
    final text = await getText(url);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }
}

// MARK: Playlists

class Playlists {
  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  static String esc(String s) => _esc(s);

  /// Same format as Player for Mac: the "group · genre" annotation carries the classification.
  static String writeXspf(List<Station> list, String title) {
    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<playlist xmlns="http://xspf.org/ns/0/" version="1">')
      ..writeln('  <title>${_esc(title)}</title>')
      ..writeln('  <trackList>');
    for (final s in list) {
      b.writeln('    <track>');
      b.writeln('      <location>${_esc(s.url)}</location>');
      b.writeln('      <title>${_esc(s.title)}</title>');
      if (s.hasLogo) b.writeln('      <image>${_esc(s.image)}</image>');
      b.writeln('      <annotation>${_esc(s.subtitle)}</annotation>');
      b.writeln('    </track>');
    }
    b
      ..writeln('  </trackList>')
      ..writeln('</playlist>');
    return b.toString();
  }

  static List<Station> parseXspf(String text) {
    final out = <Station>[];
    try {
      final doc = XmlDocument.parse(text);
      for (final t in doc.findAllElements('track')) {
        String v(String name) => t.getElement(name)?.innerText.trim() ?? '';
        final url = v('location'), title = v('title');
        if (url.isEmpty || title.isEmpty) continue;
        var annotation = v('annotation');
        if (annotation.isEmpty) annotation = 'Radios';
        var group = annotation, style = '';
        final i = annotation.lastIndexOf(' · ');
        if (i >= 0) {
          group = annotation.substring(0, i);
          style = annotation.substring(i + 3);
        }
        out.add(Station(title: title, url: url, group: group.isEmpty ? 'Radios' : group, style: style, image: v('image')));
      }
    } catch (_) {}
    return out;
  }

  static String? xspfTitle(String text) {
    try {
      return XmlDocument.parse(text).rootElement.getElement('title')?.innerText.trim();
    } catch (_) {
      return null;
    }
  }

  /// Extended M3U reader: #EXTINF (title, tvg-logo, group-title) and #EXTGRP.
  static List<Station> parseM3u(String text) {
    final out = <Station>[];
    var title = '', logo = '', group = 'Importées';
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.startsWith('#EXTGRP:')) {
        group = line.substring(8);
      } else if (line.startsWith('#EXTINF')) {
        final comma = line.indexOf(',');
        title = comma >= 0 ? line.substring(comma + 1).trim() : '';
        logo = RegExp(r'tvg-logo="([^"]*)"').firstMatch(line)?.group(1) ?? '';
        final g = RegExp(r'group-title="([^"]*)"').firstMatch(line)?.group(1);
        if (g != null) group = g;
      } else if (line.isNotEmpty && !line.startsWith('#') && line.contains('://')) {
        final parts = group.split(' / ');
        out.add(Station(
            title: title.isEmpty ? line : title,
            url: line,
            group: parts[0],
            style: parts.length > 1 ? parts[1] : '',
            image: logo));
        title = '';
        logo = '';
      }
    }
    return out;
  }
}

// MARK: Worldwide radio-browser.info directory

class RadioResult {
  RadioResult(this.name, this.url, this.favicon, this.country, this.tags, this.codec, this.bitrate);
  final String name, url, favicon, country, codec;
  final List<String> tags;
  final int bitrate;

  Station get station => Station(
      title: name,
      url: url,
      group: 'Mes ajouts',
      style: tags.isEmpty ? '' : tags.first[0].toUpperCase() + tags.first.substring(1),
      image: favicon);

  String get details => [
        if (country.isNotEmpty) country,
        if (tags.isNotEmpty) tags.take(3).join(', '),
        if (codec.isNotEmpty) bitrate > 0 ? '$codec ${bitrate}k' : codec,
      ].join(' · ');
}

class RadioBrowser {
  static const _servers = ['de1', 'nl1', 'at1', 'fi1'];

  static Future<List<RadioResult>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final results = await _fetch('name', q);
    if (results.length < 10) {
      for (final r in await _fetch('tag', q.toLowerCase())) {
        if (!results.any((x) => x.url == r.url)) results.add(r);
      }
    }
    return results;
  }

  static Future<List<RadioResult>> _fetch(String field, String value) async {
    for (final host in _servers) {
      final uri = Uri.https('$host.api.radio-browser.info', '/json/stations/search', {
        field: value,
        'limit': '40',
        'hidebroken': 'true',
        'order': 'clickcount',
        'reverse': 'true',
      });
      final list = await Net.getJson(uri.toString());
      if (list is! List) continue;
      final out = <RadioResult>[];
      for (final d in list) {
        if (d is! Map) continue;
        final name = (d['name'] as String? ?? '').trim();
        final resolved = d['url_resolved'] as String? ?? '';
        final url = resolved.isEmpty ? (d['url'] as String? ?? '') : resolved;
        if (name.isEmpty || url.isEmpty) continue;
        final tags = (d['tags'] as String? ?? '').split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
        out.add(RadioResult(name, url, d['favicon'] as String? ?? '', d['country'] as String? ?? '', tags,
            d['codec'] as String? ?? '', (d['bitrate'] as num?)?.toInt() ?? 0));
      }
      return out;
    }
    return [];
  }
}

// MARK: Current title

class TrackInfo {
  TrackInfo(this.artist, this.title, [this.coverUrl]);
  final String artist, title;
  final String? coverUrl;

  String get query => '$artist $title';
  Uri get spotify => Uri.parse('https://open.spotify.com/search/${Uri.encodeComponent(query)}');
  Uri get appleMusic => Uri.parse('https://music.apple.com/fr/search?term=${Uri.encodeQueryComponent(query)}');

  @override
  bool operator ==(Object other) => other is TrackInfo && other.artist == artist && other.title == title;

  @override
  int get hashCode => Object.hash(artist, title);
}

extension Shouting on String {
  /// "THE BEACH BOYS" becomes "The Beach Boys".
  String get unshout {
    if (this != toUpperCase() || length <= 3) return this;
    return split(' ').map((w) => w.isEmpty ? w : w[0] + w.substring(1).toLowerCase()).join(' ');
  }
}

/// Artwork of a song heard on the radio, through the Apple Music directory.
class CoverFinder {
  static Future<String?> cover(String artist, String title) async {
    final uri = Uri.https('itunes.apple.com', '/search', {'term': '$artist $title', 'entity': 'song', 'limit': '1'});
    final json = await Net.getJson(uri.toString());
    final results = json is Map ? json['results'] : null;
    if (results is! List || results.isEmpty) return null;
    final art = results.first['artworkUrl100'] as String?;
    return art?.replaceAll('100x100', '600x600');
  }
}

/// Current title of Radio France stations (FIP and its webradios, Mouv', Inter…).
class RadioFrance {
  static const _ids = {
    'franceinter': 1, 'franceinfo': 2, 'francemusique': 4, 'franceculture': 5, 'mouv': 6, 'fip': 7,
    'fiprock': 64, 'fipjazz': 65, 'fipgroove': 66, 'fipworld': 69, 'fipnouveautes': 70, 'fipreggae': 71,
    'fipelectro': 74, 'fipmetal': 77, 'fippop': 78, 'fiphiphop': 95, 'fipsacrefrancais': 96,
  };

  static int? id(String streamUrl) {
    final m = RegExp(r'icecast\.radiofrance\.fr/([a-z]+)-').firstMatch(streamUrl);
    return m == null ? null : _ids[m.group(1)];
  }

  /// Returns (title, show, delay before the next update in seconds).
  static Future<(TrackInfo?, String?, int)> now(int id) async {
    final json = await Net.getJson('https://api.radiofrance.fr/livemeta/live/$id/transistor_musical_player');
    final now = json is Map ? json['now'] : null;
    if (now is! Map) return (null, null, 30);
    final refresh = (((json['delayToRefresh'] as num?) ?? 30000) / 1000).clamp(15, 120).round();
    final second = now['secondLine'] as String? ?? '';
    final parts = second.split(' • ');
    if (parts.length >= 2) {
      final cover = now['cover'] as String?;
      return (
        TrackInfo(parts[0].unshout, parts.sublist(1).join(' • '),
            cover == null ? null : 'https://www.radiofrance.fr/pikapi/images/$cover/400x400'),
        null,
        refresh
      );
    }
    return (null, second.isEmpty ? now['firstLine'] as String? : second, refresh);
  }
}

// MARK: Podcasts

class Podcast {
  Podcast({required this.title, required this.feedUrl, this.author = '', this.artwork, this.category, List<Episode>? episodes})
      : episodes = episodes ?? [];
  String title;
  String feedUrl;
  String author;
  String? artwork;
  /// Category announced by the feed (itunes:category tag), usually in English.
  String? category;
  List<Episode> episodes;
  bool loaded = false;
}

class Episode {
  Episode({required this.title, required this.audioUrl, this.date, this.duration, this.summary = '', this.artwork, required this.podcastTitle,
      this.chaptersUrl, this.chapters});
  final String title, audioUrl, summary, podcastTitle;
  final DateTime? date;
  final Duration? duration;
  final String? artwork;
  /// Chapters: JSON file (Podcasting 2.0) or list in the feed (Podlove).
  final String? chaptersUrl;
  final List<Chapter>? chapters;
  String get id => audioUrl;

  /// The same episode with another cover (the one chosen for its podcast).
  Episode withArtwork(String? image) => Episode(title: title, audioUrl: audioUrl, date: date, duration: duration, summary: summary,
      artwork: image, podcastTitle: podcastTitle, chaptersUrl: chaptersUrl, chapters: chapters);
}

class Feeds {
  static List<Podcast> parseOpml(String text) {
    try {
      return XmlDocument.parse(text)
          .findAllElements('outline')
          .where((o) => o.getAttribute('xmlUrl') != null)
          .map((o) => Podcast(
              title: o.getAttribute('text') ?? o.getAttribute('title') ?? o.getAttribute('xmlUrl')!,
              feedUrl: o.getAttribute('xmlUrl')!))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String writeOpml(List<Podcast> list) {
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n<opml version="2.0">\n  <head><title>Mes podcasts</title></head>\n  <body>\n');
    for (final p in list) {
      final t = Playlists.esc(p.title);
      b.writeln('    <outline type="rss" text="$t" title="$t" xmlUrl="${Playlists.esc(p.feedUrl)}"/>');
    }
    b.write('  </body>\n</opml>\n');
    return b.toString();
  }

  static Future<Podcast?> load(Podcast p) async {
    final text = await Net.getText(p.feedUrl);
    if (text == null) return null;
    try {
      final channel = XmlDocument.parse(text).findAllElements('channel').first;
      final title = channel.getElement('title')?.innerText.trim() ?? '';
      final out = Podcast(
        title: p.title.isNotEmpty && p.title != p.feedUrl ? p.title : title,
        feedUrl: p.feedUrl,
        author: channel.getElement('itunes:author')?.innerText.trim() ?? '',
        artwork: channel.getElement('itunes:image')?.getAttribute('href') ??
            channel.getElement('image')?.getElement('url')?.innerText.trim() ??
            p.artwork,
        category: channel.getElement('itunes:category')?.getAttribute('text'),
      );
      for (final item in channel.findElements('item')) {
        final audio = item.getElement('enclosure')?.getAttribute('url');
        if (audio == null || audio.isEmpty) continue;
        final podlove = [
          for (final c in item.findAllElements('psc:chapter'))
            if (Chapters.parse(c.getAttribute('start')) != null)
              Chapter(Chapters.parse(c.getAttribute('start'))!, c.getAttribute('title') ?? '', image: c.getAttribute('image'), link: c.getAttribute('href'))
        ];
        out.episodes.add(Episode(
          title: item.getElement('title')?.innerText.trim() ?? tr.episode,
          audioUrl: audio,
          date: _date(item.getElement('pubDate')?.innerText.trim()),
          duration: _duration(item.getElement('itunes:duration')?.innerText.trim()),
          summary: _plain(item.getElement('itunes:summary')?.innerText ?? item.getElement('description')?.innerText ?? ''),
          artwork: item.getElement('itunes:image')?.getAttribute('href') ?? out.artwork,
          podcastTitle: out.title,
          chaptersUrl: item.getElement('podcast:chapters')?.getAttribute('url'),
          chapters: podlove.isEmpty ? null : podlove,
        ));
      }
      out.loaded = true;
      return out;
    } catch (_) {
      return null;
    }
  }

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// RSS dates: "Tue, 03 Dec 2026 06:00:00 +0100" or "… GMT".
  static DateTime? _date(String? s) {
    if (s == null || s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso;
    final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})\w*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4})?').firstMatch(s);
    if (m == null) return null;
    final month = _months[m.group(2)!.toLowerCase()];
    if (month == null) return null;
    var d = DateTime.utc(int.parse(m.group(3)!), month, int.parse(m.group(1)!), int.parse(m.group(4)!),
        int.parse(m.group(5)!), int.tryParse(m.group(6) ?? '') ?? 0);
    final tz = m.group(7);
    if (tz != null) {
      final sign = tz.startsWith('-') ? -1 : 1;
      final offset = Duration(hours: int.parse(tz.substring(1, 3)), minutes: int.parse(tz.substring(3, 5)));
      d = sign > 0 ? d.subtract(offset) : d.add(offset);
    }
    return d;
  }

  static Duration? _duration(String? s) {
    if (s == null || s.isEmpty) return null;
    final parts = s.split(':').map((p) => int.tryParse(p.trim())).toList();
    if (parts.any((p) => p == null)) return null;
    var seconds = 0;
    for (final p in parts) {
      seconds = seconds * 60 + p!;
    }
    return seconds > 0 ? Duration(seconds: seconds) : null;
  }

  static String _plain(String html) => html
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Album or music folder: Apple Music, then Deezer, then MusicBrainz (Cover Art Archive).
class AlbumCoverFinder {
  static Future<String?> cover(String artist, String album) => CoverSearch.best(artist, album);
}

/// "45 min", "1 h 12".
String shortDuration(Duration d) {
  final m = (d.inSeconds / 60).round();
  if (m < 1) return '< 1 min';
  if (m < 60) return '$m min';
  return m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
}

/// Episode date as in Podcasts: "AUJOURD'HUI", "HIER", "IL Y A 3 JOURS", "12 NOV." (or in English).
String episodeDate(DateTime d) {
  final local = d.toLocal();
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(local.year, local.month, local.day)).inDays;
  if (days == 0) return tr.episodeToday;
  if (days == 1) return tr.episodeYesterday;
  if (days > 1 && days < 7) return tr.episodeDaysAgo(days);
  return (local.year == now.year ? DateFormat.MMMd() : DateFormat.yMMMd()).format(local).toUpperCase();
}

class PodcastResult {
  PodcastResult(this.title, this.author, this.feedUrl, this.artwork);
  final String title, author, feedUrl;
  final String? artwork;
}

class PodcastDirectory {
  static Future<List<PodcastResult>> search(String query) async {
    final uri = Uri.https('itunes.apple.com', '/search',
        {'media': 'podcast', 'country': 'FR', 'limit': '30', 'term': query});
    final json = await Net.getJson(uri.toString());
    final list = json is Map ? json['results'] : null;
    if (list is! List) return [];
    return [
      for (final d in list)
        if (d is Map && d['feedUrl'] is String && d['collectionName'] is String)
          PodcastResult(d['collectionName'] as String, d['artistName'] as String? ?? '', d['feedUrl'] as String,
              (d['artworkUrl600'] ?? d['artworkUrl100']) as String?)
    ];
  }
}

String formatDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}
