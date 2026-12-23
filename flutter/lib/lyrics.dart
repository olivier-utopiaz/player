// Lyrics of album tracks: synced (the line being sung follows the music, tap a line to go to it)
// or plain. Sources, in order: the .lrc file placed next to the track (folder or Nextcloud),
// then LRCLIB (lrclib.net, a free and open database, with no account or key). Synced lyrics always
// come before plain lyrics. Same behavior as Player for Mac and iPhone (Lyrics.swift).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'l10n/l10n.dart';
import 'models.dart';
import 'nextcloud.dart';
import 'player.dart';
import 'stores.dart';

/// A line of lyrics; `time` is null for unsynced lyrics.
class LyricLine {
  const LyricLine(this.id, this.time, this.text);
  final int id;
  final Duration? time;
  final String text;
}

enum LyricsSource { file, lrclib }

class Lyrics {
  const Lyrics(this.lines, this.source, {this.instrumental = false});
  final List<LyricLine> lines;
  final LyricsSource source;
  final bool instrumental;

  bool get synced => lines.any((l) => l.time != null);

  /// Line being sung at this position (slightly ahead, so as not to seem late).
  int? currentIndex(Duration position) {
    if (!synced) return null;
    final at = position + const Duration(milliseconds: 300);
    int? found;
    for (final l in lines) {
      if (l.time != null && l.time! <= at) found = l.id;
    }
    return found;
  }

  String get sourceLabel => switch (source) {
        LyricsSource.file => tr.lyricsFromFile,
        LyricsSource.lrclib => tr.lyricsFromLrclib,
      };
}

// MARK: LRC format

class Lrc {
  static final _stamp = RegExp(r'\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]');
  static final _word = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
  static final _tag = RegExp(r'^\[([a-zA-Z#]+):(.*)\]\s*$');

  /// Reads an LRC text ("[01:23.45] lyrics"); without timestamps, we keep plain lyrics.
  /// Handles several timestamps on one line, the [offset:] tag and word-by-word "enhanced" LRC (<01:23.45>).
  static List<LyricLine> parse(String raw) {
    var offset = 0.0;
    final timed = <(double, String)>[];
    final plain = <String>[];

    for (final rawLine in raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      final line = rawLine.trim();
      // Header tags: [ar:…], [ti:…], [offset:+200]…
      final tag = _tag.firstMatch(line);
      if (tag != null) {
        if (tag.group(1)!.toLowerCase() == 'offset') {
          final ms = double.tryParse(tag.group(2)!.trim());
          if (ms != null) offset = ms / 1000;
        }
        continue;
      }
      final stamps = _stamp.allMatches(line).toList();
      if (stamps.isEmpty) {
        plain.add(line);
        continue;
      }
      final text = line.replaceAll(_stamp, '').replaceAll(_word, '').trim();
      for (final m in stamps) {
        final min = double.tryParse(m.group(1)!) ?? 0;
        final sec = double.tryParse(m.group(2)!.replaceAll(':', '.')) ?? 0;
        // A positive offset makes the lyrics arrive earlier.
        final t = min * 60 + sec - offset;
        timed.add((t < 0 ? 0 : t, text));
      }
    }

    if (timed.isNotEmpty) {
      timed.sort((a, b) => a.$1.compareTo(b.$1));
      // Empty lines mark pauses: only one in a row, and none at the start or end.
      final out = <LyricLine>[];
      for (final (t, text) in timed) {
        if (text.isEmpty && (out.isEmpty || out.last.text.isEmpty)) continue;
        out.add(LyricLine(out.length, Duration(milliseconds: (t * 1000).round()), text));
      }
      while (out.isNotEmpty && out.last.text.isEmpty) {
        out.removeLast();
      }
      return out;
    }
    // Plain lyrics: we remove the empty lines at the start and end.
    var start = 0, end = plain.length;
    while (start < end && plain[start].isEmpty) {
      start++;
    }
    while (end > start && plain[end - 1].isEmpty) {
      end--;
    }
    return [for (var i = start; i < end; i++) LyricLine(i - start, null, plain[i])];
  }
}

// MARK: Search

/// What we ask LRCLIB for. `guess`: deduced from the names rather than read, so the answer is checked more closely.
typedef LyricsQuery = ({String artist, String album, String title, bool guess});

class LyricsFinder {
  /// Online search allowed ("Search for lyrics on the internet" setting).
  static bool get onlineEnabled => prefs.getBool('lyrics-online') ?? true;
  static Future<void> setOnlineEnabled(bool on) => prefs.setBool('lyrics-online', on);

  /// Artist and album, taken from the tracks' "Artist · Album" subtitle.
  static (String, String) artistAlbum(Media m) {
    final parts = m.subtitle.split(' · ');
    if (parts.length >= 2) return (parts.first, parts.sublist(1).join(' · '));
    return ('', m.subtitle);
  }

  /// Questions to ask LRCLIB, in order, from folder and file names: first the names as they are, then the other
  /// usual ways of naming files ("Artist - Title", "Artist - Album", album directly in a genre folder).
  /// Those are guesses: we only make them when the duration is known, to reject another track's lyrics.
  static List<LyricsQuery> queries({required String title, required String artist, required String album, required bool hasDuration}) {
    final inTitle = _halves(title), inAlbum = _halves(album);
    // "Artist - Title" with the artist we already know: the title is what follows.
    if (inTitle != null && artist.isNotEmpty && _same(inTitle.$1, artist) && !_version.hasMatch(inTitle.$2)) {
      return [(artist: artist, album: album, title: inTitle.$2, guess: false)];
    }
    final out = <LyricsQuery>[(artist: artist, album: album, title: title, guess: false)];
    if (!hasDuration) return out;
    var realAlbum = album;
    if (inAlbum != null) {
      realAlbum = inAlbum.$2;
      // "1994 - Album": a year is not an artist.
      if (!RegExp(r'^\d{4}$').hasMatch(inAlbum.$1) && !_same(inAlbum.$1, artist)) {
        final t = inTitle != null && _same(inTitle.$1, inAlbum.$1) ? inTitle.$2 : title;
        out.add((artist: inAlbum.$1, album: realAlbum, title: t, guess: true));
      }
    }
    // "Title - Live" is not "Artist - Title".
    if (inTitle != null && !_version.hasMatch(inTitle.$2)) {
      out.add((artist: inTitle.$1, album: realAlbum, title: inTitle.$2, guess: true));
    }
    if (realAlbum.isNotEmpty) out.add((artist: '', album: realAlbum, title: title, guess: true));
    return out.toSet().toList();
  }

  /// "Live", "Live at the Olympia", "2011 Remaster"… but not "Live Forever".
  static final _version = RegExp(
      r'^(live|live (at|in|from|on|à|au|en)\b.*|(.*\s)?(remaster(ed)?|version|mix|remix|edit|demo|acoustic|acoustique|instrumental|mono|stereo|bonus|bonus track)(\s+\d{4})?)$',
      caseSensitive: false);

  /// "Left - Right", if both sides have something.
  static (String, String)? _halves(String s) {
    final i = s.indexOf(' - ');
    if (i < 0) return null;
    final left = s.substring(0, i).trim(), right = s.substring(i + 3).trim();
    return left.isEmpty || right.isEmpty ? null : (left, right);
  }

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  /// Accents in file names can be stored in two pieces (e + ^), which LRCLIB does not recognize.
  static String clean(String s) {
    final out = StringBuffer();
    final chars = s.trim().runes.toList();
    for (var i = 0; i < chars.length; i++) {
      final c = String.fromCharCode(chars[i]);
      final accents = i + 1 < chars.length ? _accents[chars[i + 1]] : null;
      final at = accents?.$1.indexOf(c) ?? -1;
      if (at >= 0) {
        out.write(accents!.$2[at]);
        i++;
      } else {
        out.write(c);
      }
    }
    return out.toString();
  }

  /// Combining accent: letters, then the same letters with the accent.
  static const _accents = <int, (String, String)>{
    0x300: ('AEIOUaeiou', 'ÀÈÌÒÙàèìòù'),
    0x301: ('AEIOUYaeiouyCcNnSsZz', 'ÁÉÍÓÚÝáéíóúýĆćŃńŚśŹź'),
    0x302: ('AEIOUaeiou', 'ÂÊÎÔÛâêîôû'),
    0x303: ('ANOano', 'ÃÑÕãñõ'),
    0x308: ('AEIOUYaeiouy', 'ÄËÏÖÜŸäëïöüÿ'),
    0x30A: ('AUau', 'ÅŮåů'),
    0x30C: ('CDENRSTZcenrsz', 'ČĎĚŇŘŠŤŽčěňřšž'),
    0x327: ('CScs', 'ÇŞçş'),
  };

  /// `retry`: asked by hand, so a "nothing found" kept in cache does not count.
  static Future<Lyrics?> find(Media m, Duration duration, {bool retry = false, bool Function()? stopped}) async {
    Lyrics? fallback;
    final text = await sidecar(m.url);
    if (text != null) {
      final lines = Lrc.parse(text);
      if (lines.isNotEmpty) {
        final l = Lyrics(lines, LyricsSource.file);
        if (l.synced) return l;
        fallback = l;
      }
    }
    if (onlineEnabled) {
      final online = await LrcLib.lyrics(m, duration, retry: retry, stopped: stopped);
      if (online != null && (online.synced || online.instrumental || fallback == null)) return online;
    }
    return fallback;
  }

  /// "Track.lrc" file next to "Track.flac", on disk or on Nextcloud.
  static Future<String?> sidecar(String url) async {
    final remote = url.startsWith('http');
    // A server other than Nextcloud (Bandcamp, Subsonic) has no file next to the track.
    if (remote && !nextcloud.owns(url)) return null;
    final dot = url.lastIndexOf('.');
    final slash = url.lastIndexOf(remote ? '/' : Platform.pathSeparator);
    if (dot <= slash) return null;
    final base = url.substring(0, dot);
    for (final ext in const ['lrc', 'LRC', 'txt']) {
      final candidate = '$base.$ext';
      String? text;
      try {
        if (remote) {
          final r = await http.get(Uri.parse(candidate), headers: nextcloud.headersFor(candidate)).timeout(const Duration(seconds: 10));
          if (r.statusCode < 400) text = utf8.decode(r.bodyBytes, allowMalformed: true);
        } else {
          final f = File(candidate);
          if (await f.exists()) {
            final bytes = await f.readAsBytes();
            text = _decode(bytes);
          }
        }
      } catch (_) {}
      if (text == null || text.trim().isEmpty) continue;
      // A .txt is only kept if it contains timestamps.
      if (ext == 'txt' && !text.contains('[0')) continue;
      return text;
    }
    return null;
  }

  /// UTF-8 most of the time; old .lrc files are sometimes in Latin-1.
  static String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }
}

// MARK: LRCLIB

class LrcLib {
  static const _agent = 'Player (https://github.com/olivier-utopiaz/player)';
  static Directory? _folder;

  static Future<Directory> _cache() async {
    if (_folder != null) return _folder!;
    final base = await getApplicationCacheDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}Paroles');
    await dir.create(recursive: true);
    return _folder = dir;
  }

  /// How the search is done; "nothing found" kept by an older version is searched again.
  static const searchVersion = 2;

  /// "Nothing found" is retried after a week (LRCLIB grows on its own), when asked by hand,
  /// or when it comes from an older way of searching.
  static bool isUsable(Map<String, dynamic> c, {required bool retry, DateTime? now}) {
    if (c['synced'] != null || c['plain'] != null || c['instrumental'] == true) return true;
    final age = (now ?? DateTime.now()).difference(DateTime.tryParse(c['date'] as String? ?? '') ?? DateTime(1970));
    return !retry && c['search'] == searchVersion && age < const Duration(days: 7);
  }

  /// Beyond this, we ask nothing more: the user is waiting.
  static const _patience = Duration(seconds: 20);

  static Future<Lyrics?> lyrics(Media m, Duration duration, {bool retry = false, bool Function()? stopped}) async {
    final names = LyricsFinder.artistAlbum(m);
    final artist = LyricsFinder.clean(names.$1), album = LyricsFinder.clean(names.$2);
    final title = LyricsFinder.clean(m.title);
    if (title.isEmpty) return null;
    final file = File('${(await _cache()).path}${Platform.pathSeparator}${_key('$artist|$album|$title')}.json');

    Map<String, dynamic>? cached;
    try {
      if (await file.exists()) {
        final c = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        if (isUsable(c, retry: retry)) cached = c;
      }
    } catch (_) {}

    if (cached == null) {
      Map<String, dynamic>? record;
      var failed = false;
      final watch = Stopwatch()..start();
      for (final q in LyricsFinder.queries(title: title, artist: artist, album: album, hasDuration: duration > Duration.zero)) {
        // The track has changed, or the server is too slow.
        if ((stopped?.call() ?? false) || watch.elapsed > _patience) {
          failed = true;
          break;
        }
        final (ok, answer) = await _fetch(q, duration);
        if (!ok) {
          failed = true;
          continue;
        }
        if (answer != null) {
          record = answer;
          break;
        }
      }
      // Network error: we keep nothing, and will try again.
      if (record == null && failed) return null;
      // Without the duration, the search was not complete: "nothing found" will not be kept.
      cached = {
        'synced': record?['syncedLyrics'],
        'plain': record?['plainLyrics'],
        'instrumental': record?['instrumental'] == true,
        'date': DateTime.now().toIso8601String(),
        'search': duration > Duration.zero ? searchVersion : null,
      };
      try {
        await file.writeAsString(jsonEncode(cached));
      } catch (_) {}
    }
    if (cached['instrumental'] == true) return const Lyrics([], LyricsSource.lrclib, instrumental: true);
    for (final text in [cached['synced'], cached['plain']].whereType<String>()) {
      final lines = Lrc.parse(text);
      if (lines.isNotEmpty) return Lyrics(lines, LyricsSource.lrclib);
    }
    return null;
  }

  /// (false, null): network error; (true, null): LRCLIB does not know this track.
  static Future<(bool, Map<String, dynamic>?)> _fetch(LyricsQuery query, Duration duration) async {
    final (:artist, :album, :title, :guess) = query;
    final seconds = duration.inMilliseconds / 1000;
    bool has(Map<String, dynamic> r, String k) => (r[k] as String?)?.isNotEmpty ?? false;
    bool hasLyrics(Map<String, dynamic> r) => has(r, 'syncedLyrics') || has(r, 'plainLyrics') || r['instrumental'] == true;
    // 1. Exact match (artist, title, album, duration within ±2 s).
    if (artist.isNotEmpty) {
      final q = {
        'artist_name': artist,
        'track_name': title,
        if (album.isNotEmpty) 'album_name': album,
        if (seconds >= 1 && seconds <= 3600) 'duration': '${seconds.round()}',
      };
      final (ok, data) = await _get('get', q);
      if (!ok) return (false, null);
      if (data is Map<String, dynamic> && hasLyrics(data)) return (true, data);
    }
    // 2. Broader search, without "(Remastered 2011)" or "- Live": we keep the best answer.
    final q = {
      'track_name': cleaned(title),
      if (artist.isNotEmpty) 'artist_name': artist else if (album.isNotEmpty) 'album_name': album,
    };
    final (ok, data) = await _get('search', q);
    if (!ok) return (false, null);
    if (data is! List) return (true, null);
    final near = data.whereType<Map<String, dynamic>>().where((r) {
      final d = (r['duration'] as num?)?.toDouble();
      if (guess) {
        if (d == null || (d - seconds).abs() > 2) return false;
        // Without the artist, the album must be the right one.
        return artist.isNotEmpty || cleaned(r['albumName'] as String? ?? '').toLowerCase() == cleaned(album).toLowerCase();
      }
      return seconds <= 0 || d == null || (d - seconds).abs() <= 4;
    }).toList();
    final best = near.where((r) => has(r, 'syncedLyrics')).firstOrNull ??
        near.where(hasLyrics).firstOrNull;
    return (true, best);
  }

  /// (false, null): network error; (true, null): not found (404).
  static Future<(bool, dynamic)> _get(String path, Map<String, String> query) async {
    try {
      final uri = Uri.https('lrclib.net', '/api/$path', query);
      final r = await http.get(uri, headers: {'User-Agent': _agent}).timeout(const Duration(seconds: 12));
      if (r.statusCode == 404) return (true, null);
      if (r.statusCode >= 400) return (false, null);
      return (true, jsonDecode(utf8.decode(r.bodyBytes)));
    } catch (_) {
      return (false, null);
    }
  }

  static String cleaned(String title) {
    var t = title.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '');
    final dash = t.indexOf(' - ');
    if (dash >= 0) t = t.substring(0, dash);
    t = t.trim();
    return t.isEmpty ? title : t;
  }

  static String _key(String s) {
    var h = 5381;
    for (final b in utf8.encode(s.toLowerCase())) {
      h = ((h * 33) ^ b) & 0xFFFFFFFFFFFF;
    }
    return h.toRadixString(36);
  }
}

// MARK: Lyrics of the current track

enum LyricsState { idle, loading, loaded, none }

/// Keeps the lyrics of the current track, so they are not searched again every time it opens.
class LyricsModel extends ChangeNotifier {
  LyricsState state = LyricsState.idle;
  Lyrics? lyrics;
  String? _itemId;

  /// Lyrics shown in place of the artwork in the full player.
  final visible = ValueNotifier<bool>(false);

  Future<void> load(Media? m, {bool retry = false}) async {
    if (m == null || m.kind != MediaKind.track) {
      _itemId = null;
      _set(LyricsState.idle, null);
      return;
    }
    if (_itemId == m.id && state != LyricsState.idle) return;
    _itemId = m.id;
    _set(LyricsState.loading, null);
    // The exact duration helps LRCLIB find the right version: we wait a few seconds for it.
    var duration = m.duration ?? player.duration.value ?? Duration.zero;
    for (var i = 0; i < 10 && duration <= Duration.zero; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // Another track has started: this duration is no longer ours.
      if (_itemId != m.id) return;
      duration = player.duration.value ?? Duration.zero;
    }
    final found = await LyricsFinder.find(m, duration, retry: retry, stopped: () => _itemId != m.id);
    if (_itemId != m.id) return;
    _set(found == null ? LyricsState.none : LyricsState.loaded, found);
  }

  /// New attempt (after a network outage, or a .lrc added since).
  Future<void> reload(Media? m) {
    _itemId = null;
    return load(m, retry: true);
  }

  void _set(LyricsState s, Lyrics? l) {
    state = s;
    lyrics = l;
    notifyListeners();
  }
}

final lyricsModel = LyricsModel();

// MARK: Display

/// Lyrics that scroll with the music; tap a line to go to it.
class LyricsView extends StatefulWidget {
  const LyricsView({super.key, this.fontSize = 24, this.color = Colors.white});
  final double fontSize;

  /// White over the artwork's colors, or the color of a display (Retro 2000, Hi-fi 80).
  final Color color;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  int? _current;

  @override
  void initState() {
    super.initState();
    player.addListener(_itemChanged);
    player.position.addListener(_follow);
    _itemChanged();
  }

  @override
  void dispose() {
    player.removeListener(_itemChanged);
    player.position.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  void _itemChanged() {
    if (lyricsModel._itemId != player.current?.id) {
      _keys.clear();
      _current = null;
      lyricsModel.load(player.current);
    }
  }

  /// The line being sung changes: we bring it back to the middle.
  void _follow() {
    final l = lyricsModel.lyrics;
    if (l == null) return;
    final i = l.currentIndex(player.position.value);
    if (i == _current) return;
    setState(() => _current = i);
    final ctx = i == null ? null : _keys[i]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.5, duration: const Duration(milliseconds: 450), curve: Curves.easeInOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: lyricsModel,
      builder: (context, _) {
        final l = lyricsModel.lyrics;
        if (lyricsModel.state == LyricsState.none || (lyricsModel.state == LyricsState.loaded && l == null)) {
          return _message(tr.noLyrics,
              detail: LyricsFinder.onlineEnabled ? tr.noLyricsHelp : tr.noLyricsOfflineHelp, retry: true);
        }
        if (l == null) return Center(child: CircularProgressIndicator(color: widget.color));
        if (l.instrumental) return _message(tr.instrumental);
        return _lines(l);
      },
    );
  }

  Widget _lines(Lyrics l) {
    final size = widget.fontSize;
    _current ??= l.currentIndex(player.position.value);
    return ShaderMask(
      // Lines fade out gently at the top and bottom.
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
        stops: [0, 0.08, 0.92, 1],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      // Everything is built at once (a few dozen lines): this way any line can be brought to the middle.
      child: SingleChildScrollView(
        controller: _scroll,
        padding: EdgeInsets.symmetric(vertical: l.synced ? 120 : 16, horizontal: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final line in l.lines)
            Padding(
              key: _keys.putIfAbsent(line.id, GlobalKey.new),
              padding: EdgeInsets.only(bottom: size * 0.7),
              child: _line(line, l.synced),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(l.sourceLabel, style: TextStyle(color: widget.color.withValues(alpha: 0.54), fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }

  Widget _line(LyricLine line, bool synced) {
    final size = widget.fontSize;
    final isCurrent = line.id == _current;
    final past = (_current ?? -1) > line.id;
    if (line.text.isEmpty) {
      // Instrumental break: three subtle dots.
      return Text('• • •',
          style: TextStyle(fontSize: size * 0.7, fontWeight: FontWeight.bold, color: widget.color.withValues(alpha: isCurrent ? 0.9 : 0.3)));
    }
    if (synced && line.time != null) {
      return Semantics(
        button: true,
        hint: tr.goTo(formatDuration(line.time!)),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            player.seek(line.time!);
            if (!player.isPlaying) player.toggle();
          },
          child: AnimatedScale(
            scale: isCurrent ? 1 : 0.97,
            alignment: Alignment.centerLeft,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutBack,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 350),
              style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.bold,
                height: 1.25,
                color: widget.color.withValues(alpha: isCurrent ? 1 : (past ? 0.4 : 0.5)),
              ),
              child: Text(line.text),
            ),
          ),
        ),
      );
    }
    return SelectableText(line.text,
        style: TextStyle(fontSize: size * 0.75, fontWeight: FontWeight.w600, height: 1.3, color: widget.color.withValues(alpha: 0.85)));
  }

  Widget _message(String title, {String? detail, bool retry = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lyrics_outlined, size: 32, color: widget.color.withValues(alpha: 0.54)),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center, style: TextStyle(color: widget.color, fontSize: 17, fontWeight: FontWeight.w600)),
            if (detail != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(detail, textAlign: TextAlign.center, style: TextStyle(color: widget.color.withValues(alpha: 0.6))),
              ),
            if (retry)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: widget.color, side: BorderSide(color: widget.color.withValues(alpha: 0.54))),
                  onPressed: () => lyricsModel.reload(player.current),
                  child: Text(tr.retry),
                ),
              ),
          ]),
        ),
      );
}
