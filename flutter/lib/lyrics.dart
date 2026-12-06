// Paroles des morceaux d'album : synchronisées (la ligne chantée suit la musique, on touche une ligne pour y aller)
// ou simples. Trois sources, dans l'ordre : le fichier .lrc posé à côté du morceau (dossier ou Nextcloud),
// puis LRCLIB (lrclib.net, base libre et gratuite, sans compte ni clé). Des paroles synchronisées passent
// toujours avant des paroles simples. Même comportement que Player Mac et iPhone (Lyrics.swift).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'models.dart';
import 'nextcloud.dart';
import 'player.dart';
import 'stores.dart';

/// Une ligne de paroles ; `time` est nul pour des paroles non synchronisées.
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

  /// Ligne chantée à cette position (avec un peu d'avance, pour ne pas paraître en retard).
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
        LyricsSource.file => 'Paroles : fichier .lrc',
        LyricsSource.lrclib => 'Paroles : LRCLIB',
      };
}

// MARK: Format LRC

class Lrc {
  static final _stamp = RegExp(r'\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]');
  static final _word = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
  static final _tag = RegExp(r'^\[([a-zA-Z#]+):(.*)\]\s*$');

  /// Lit un texte LRC (« [01:23.45] paroles ») ; sans repère de temps, on garde des paroles simples.
  /// Gère plusieurs repères sur une ligne, la balise [offset:] et le LRC « enrichi » mot à mot (<01:23.45>).
  static List<LyricLine> parse(String raw) {
    var offset = 0.0;
    final timed = <(double, String)>[];
    final plain = <String>[];

    for (final rawLine in raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      final line = rawLine.trim();
      // Balises d'en-tête : [ar:…], [ti:…], [offset:+200]…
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
        // Un décalage positif fait arriver les paroles plus tôt.
        final t = min * 60 + sec - offset;
        timed.add((t < 0 ? 0 : t, text));
      }
    }

    if (timed.isNotEmpty) {
      timed.sort((a, b) => a.$1.compareTo(b.$1));
      // Les lignes vides marquent des pauses : une seule d'affilée, et pas au début ni à la fin.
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
    // Paroles simples : on retire les lignes vides en tête et en fin.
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

// MARK: Recherche

class LyricsFinder {
  /// Recherche en ligne autorisée (réglage « Chercher les paroles sur internet »).
  static bool get onlineEnabled => prefs.getBool('lyrics-online') ?? true;
  static Future<void> setOnlineEnabled(bool on) => prefs.setBool('lyrics-online', on);

  /// Artiste et album, tirés du sous-titre « Artiste · Album » des morceaux.
  static (String, String) artistAlbum(Media m) {
    final parts = m.subtitle.split(' · ');
    if (parts.length >= 2) return (parts.first, parts.sublist(1).join(' · '));
    return ('', m.subtitle);
  }

  static Future<Lyrics?> find(Media m, Duration duration) async {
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
      final online = await LrcLib.lyrics(m, duration);
      if (online != null && (online.synced || online.instrumental || fallback == null)) return online;
    }
    return fallback;
  }

  /// Fichier « Morceau.lrc » à côté de « Morceau.flac », sur le disque ou sur Nextcloud.
  static Future<String?> sidecar(String url) async {
    final remote = url.startsWith('http');
    // Un serveur autre que Nextcloud (Bandcamp, Subsonic) n'a pas de fichier à côté du morceau.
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
      // Un .txt n'est retenu que s'il contient des repères de temps.
      if (ext == 'txt' && !text.contains('[0')) continue;
      return text;
    }
    return null;
  }

  /// UTF-8 le plus souvent ; les vieux .lrc sont parfois en Latin-1.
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

  static Future<Lyrics?> lyrics(Media m, Duration duration) async {
    final (artist, album) = LyricsFinder.artistAlbum(m);
    final title = m.title.trim();
    if (title.isEmpty) return null;
    final file = File('${(await _cache()).path}${Platform.pathSeparator}${_key('$artist|$album|$title')}.json');

    Map<String, dynamic>? cached;
    try {
      if (await file.exists()) {
        final c = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        final found = c['synced'] != null || c['plain'] != null || c['instrumental'] == true;
        final age = DateTime.now().difference(DateTime.tryParse(c['date'] as String? ?? '') ?? DateTime(1970));
        // « Rien trouvé » est retenté au bout d'une semaine : LRCLIB s'enrichit tout seul.
        if (found || age < const Duration(days: 7)) cached = c;
      }
    } catch (_) {}

    if (cached == null) {
      final (ok, record) = await _fetch(artist, album, title, duration);
      // Erreur réseau : on ne retient rien, on réessaiera.
      if (!ok) return null;
      cached = {
        'synced': record?['syncedLyrics'],
        'plain': record?['plainLyrics'],
        'instrumental': record?['instrumental'] == true,
        'date': DateTime.now().toIso8601String(),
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

  /// (false, null) : erreur réseau ; (true, null) : LRCLIB ne connaît pas ce morceau.
  static Future<(bool, Map<String, dynamic>?)> _fetch(String artist, String album, String title, Duration duration) async {
    final seconds = duration.inMilliseconds / 1000;
    // 1. Correspondance exacte (artiste, titre, album, durée à ±2 s).
    if (artist.isNotEmpty) {
      final q = {
        'artist_name': artist,
        'track_name': title,
        if (album.isNotEmpty) 'album_name': album,
        if (seconds >= 1 && seconds <= 3600) 'duration': '${seconds.round()}',
      };
      final (ok, data) = await _get('get', q);
      if (!ok) return (false, null);
      if (data is Map<String, dynamic>) return (true, data);
    }
    // 2. Recherche plus large, sans « (Remastered 2011) » ni « - Live » : on garde la meilleure réponse.
    final q = {
      'track_name': cleaned(title),
      if (artist.isNotEmpty) 'artist_name': artist else if (album.isNotEmpty) 'album_name': album,
    };
    final (ok, data) = await _get('search', q);
    if (!ok) return (false, null);
    if (data is! List) return (true, null);
    final near = data.whereType<Map<String, dynamic>>().where((r) {
      final d = (r['duration'] as num?)?.toDouble();
      return seconds <= 0 || d == null || (d - seconds).abs() <= 4;
    }).toList();
    bool has(Map<String, dynamic> r, String k) => (r[k] as String?)?.isNotEmpty ?? false;
    final best = near.where((r) => has(r, 'syncedLyrics')).firstOrNull ??
        near.where((r) => has(r, 'plainLyrics') || r['instrumental'] == true).firstOrNull;
    return (true, best);
  }

  /// (false, null) : erreur réseau ; (true, null) : introuvable (404).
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

// MARK: Paroles du morceau en cours

enum LyricsState { idle, loading, loaded, none }

/// Garde les paroles du morceau en cours, pour ne pas les rechercher à chaque ouverture.
class LyricsModel extends ChangeNotifier {
  LyricsState state = LyricsState.idle;
  Lyrics? lyrics;
  String? _itemId;

  /// Paroles affichées à la place de la pochette dans le grand lecteur.
  final visible = ValueNotifier<bool>(false);

  Future<void> load(Media? m) async {
    if (m == null || m.kind != MediaKind.track) {
      _itemId = null;
      _set(LyricsState.idle, null);
      return;
    }
    if (_itemId == m.id && state != LyricsState.idle) return;
    _itemId = m.id;
    _set(LyricsState.loading, null);
    // La durée exacte aide LRCLIB à trouver la bonne version : on l'attend quelques secondes.
    var duration = m.duration ?? player.duration.value ?? Duration.zero;
    for (var i = 0; i < 10 && duration <= Duration.zero; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      duration = player.duration.value ?? Duration.zero;
    }
    final found = await LyricsFinder.find(m, duration);
    if (_itemId != m.id) return;
    _set(found == null ? LyricsState.none : LyricsState.loaded, found);
  }

  /// Nouvel essai (après une coupure réseau, ou un .lrc ajouté depuis).
  Future<void> reload(Media? m) {
    _itemId = null;
    return load(m);
  }

  void _set(LyricsState s, Lyrics? l) {
    state = s;
    lyrics = l;
    notifyListeners();
  }
}

final lyricsModel = LyricsModel();

// MARK: Affichage

/// Paroles qui défilent avec la musique ; on touche une ligne pour s'y rendre.
class LyricsView extends StatefulWidget {
  const LyricsView({super.key, this.fontSize = 24});
  final double fontSize;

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

  /// La ligne chantée change : on la remet au milieu.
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
          return _message('Pas de paroles trouvées pour ce morceau.',
              detail: 'Ajoute un fichier .lrc du même nom à côté du morceau, ou réessaie plus tard.', retry: true);
        }
        if (l == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
        if (l.instrumental) return _message('Morceau instrumental');
        return _lines(l);
      },
    );
  }

  Widget _lines(Lyrics l) {
    final size = widget.fontSize;
    _current ??= l.currentIndex(player.position.value);
    return ShaderMask(
      // Les lignes s'effacent doucement en haut et en bas.
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
        stops: [0, 0.08, 0.92, 1],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      // Tout est construit d'un coup (quelques dizaines de lignes) : on peut ainsi amener n'importe quelle ligne au milieu.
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
            child: Text(l.sourceLabel, style: const TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.w600)),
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
      // Pause instrumentale : trois points discrets.
      return Text('• • •',
          style: TextStyle(fontSize: size * 0.7, fontWeight: FontWeight.bold, color: Colors.white.withValues(alpha: isCurrent ? 0.9 : 0.3)));
    }
    if (synced && line.time != null) {
      return Semantics(
        button: true,
        hint: 'Aller à ${formatDuration(line.time!)}',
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
                color: Colors.white.withValues(alpha: isCurrent ? 1 : (past ? 0.4 : 0.5)),
              ),
              child: Text(line.text),
            ),
          ),
        ),
      );
    }
    return SelectableText(line.text,
        style: TextStyle(fontSize: size * 0.75, fontWeight: FontWeight.w600, height: 1.3, color: Colors.white.withValues(alpha: 0.85)));
  }

  Widget _message(String title, {String? detail, bool retry = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lyrics_outlined, size: 32, color: Colors.white54),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
            if (detail != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(detail, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60)),
              ),
            if (retry)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                  onPressed: () => lyricsModel.reload(player.current),
                  child: const Text('Réessayer'),
                ),
              ),
          ]),
        ),
      );
}
