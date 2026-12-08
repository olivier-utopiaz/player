// Covers, release date and credits of an album, from three free online databases that need no account:
// the Apple Music directory, Deezer, and MusicBrainz with Cover Art Archive.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'folders.dart';
import 'history.dart';
import 'l10n/l10n.dart';
import 'models.dart';
import 'nextcloud.dart';
import 'stores.dart';
import 'ui.dart';

// MARK: Cleaned-up folder names

class NameCleaner {
  /// "Guardians.of.the.Galaxy.Deluxe [FLAC] (2014)" becomes "Guardians of the Galaxy".
  static String album(String s) {
    var t = s;
    if (!t.contains(' ') && (t.contains('.') || t.contains('_'))) t = t.replaceAll('.', ' ').replaceAll('_', ' ');
    t = t
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .replaceAll(RegExp(r'\((?:19|20)\d\d\)'), '')
        .replaceAll(RegExp(r'\((?:CD|Disc|Disque)\s*\d+\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\b(deluxe|remaster(ed)?|edition|expanded|flac|mp3|320|24bit|hi-?res|web)\b.*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'^\d{4}\s*[-–]\s*'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    return t.replaceAll(RegExp(r'^[\s\-–()]+|[\s\-–()]+$'), '');
  }

  /// "B.O", "OST", "Soundtrack" are not artists: we then search by title only.
  static bool isSoundtrack(String artist) {
    final n = normalize(artist).replaceAll('.', '');
    return const ['bo', 'ost', 'soundtrack', 'bande originale', 'bande son', 'musique de film', 'b o', 'compilation', 'various', 'various artists', 'va']
        .contains(n);
  }

  static String artist(String s) => isSoundtrack(s) ? '' : s;
}

bool sameTitle(String a, String b) {
  final x = normalize(NameCleaner.album(a)), y = normalize(NameCleaner.album(b));
  return x.isNotEmpty && (x == y || x.contains(y) || y.contains(x));
}

// MARK: Covers

class CoverCandidate {
  CoverCandidate(this.image, this.thumb, this.source, this.title, this.artist, this.year);
  final String image, thumb, source, title, artist, year;
}

class CoverSearch {
  static Future<List<CoverCandidate>> candidates(String artist, String album) async {
    final a = NameCleaner.artist(artist), t = NameCleaner.album(album);
    final r = await Future.wait([apple(a, t), deezer(a, t), musicBrainz(a, t)]);
    final seen = <String>{};
    return [for (final l in r) ...l].where((c) => seen.add(c.image)).toList();
  }

  static Future<String?> best(String artist, String album) async {
    final a = NameCleaner.artist(artist), t = NameCleaner.album(album);
    for (final source in [apple, deezer, musicBrainz]) {
      final hit = (await source(a, t)).where((c) => sameTitle(c.title, t)).firstOrNull;
      if (hit != null) return hit.image;
    }
    return null;
  }

  static Future<List<CoverCandidate>> apple(String artist, String album) async {
    final uri = Uri.https('itunes.apple.com', '/search', {'term': '$artist $album'.trim(), 'entity': 'album', 'country': 'fr', 'limit': '6'});
    final json = await Net.getJson(uri.toString());
    final list = json is Map ? json['results'] : null;
    if (list is! List) return [];
    return [
      for (final r in list.whereType<Map>())
        if (r['artworkUrl100'] is String)
          CoverCandidate((r['artworkUrl100'] as String).replaceAll('100x100', '1200x1200'), (r['artworkUrl100'] as String).replaceAll('100x100', '300x300'),
              'Apple Music', r['collectionName'] as String? ?? '', r['artistName'] as String? ?? '', (r['releaseDate'] as String? ?? '').padRight(4).substring(0, 4).trim()),
    ];
  }

  static Future<List<CoverCandidate>> deezer(String artist, String album) async {
    final q = artist.isEmpty ? album : 'artist:"$artist" album:"$album"';
    final json = await Net.getJson(Uri.https('api.deezer.com', '/search/album', {'q': q, 'limit': '6'}).toString());
    final list = json is Map ? json['data'] : null;
    if (list is! List) return [];
    return [
      for (final r in list.whereType<Map>())
        if ((r['cover_xl'] as String? ?? '').isNotEmpty)
          CoverCandidate(r['cover_xl'] as String, r['cover_medium'] as String? ?? r['cover_xl'] as String, 'Deezer', r['title'] as String? ?? '',
              (r['artist'] is Map ? r['artist']['name'] as String? : null) ?? '', ''),
    ];
  }

  static Future<List<CoverCandidate>> musicBrainz(String artist, String album) async {
    final releases = await MusicBrainz.searchReleases(artist, album, 5);
    return [
      for (final r in releases)
        CoverCandidate('https://coverartarchive.org/release/${r.id}/front-1200', 'https://coverartarchive.org/release/${r.id}/front-250', 'MusicBrainz',
            r.title, r.artist, r.date.padRight(4).substring(0, 4).trim()),
    ];
  }
}

// MARK: MusicBrainz (at most one request per second)

class MbRelease {
  MbRelease(this.id, this.title, this.artist, this.date, this.score);
  final String id, title, artist, date;
  final int score;
}

class MusicBrainz {
  static Future<void> _queue = Future.value();

  static Future<Map?> _get(String path, Map<String, String> query) {
    final done = Completer<Map?>();
    _queue = _queue.then((_) async {
      try {
        final uri = Uri.https('musicbrainz.org', '/ws/2/$path', {...query, 'fmt': 'json'});
        final res = await http.get(uri, headers: {'User-Agent': 'Player/0.3 ( https://github.com/olivier-utopiaz/player )'}).timeout(const Duration(seconds: 20));
        done.complete(res.statusCode == 200 ? jsonDecode(utf8.decode(res.bodyBytes)) as Map : null);
      } catch (_) {
        done.complete(null);
      }
      await Future<void>.delayed(const Duration(milliseconds: 1100));
    });
    return done.future;
  }

  static Future<List<MbRelease>> searchReleases(String artist, String album, int limit) async {
    String esc(String s) => s.replaceAll('"', '');
    var q = 'release:"${esc(album)}"';
    q += artist.isEmpty ? ' AND secondarytype:soundtrack' : ' AND artist:"${esc(artist)}"';
    final json = await _get('release', {'query': q, 'limit': '$limit'});
    final list = json?['releases'];
    if (list is! List) return [];
    return [
      for (final r in list.whereType<Map>())
        MbRelease(r['id'] as String, r['title'] as String? ?? '',
            (r['artist-credit'] as List? ?? []).whereType<Map>().map((c) => c['name'] as String? ?? '').join(', '), r['date'] as String? ?? '',
            (r['score'] as num?)?.toInt() ?? 0),
    ];
  }

  static Future<Map?> lookup(String id) =>
      _get('release/$id', {'inc': 'artist-credits+labels+recordings+artist-rels+recording-level-rels+work-rels+work-level-rels+release-groups'});
}

// MARK: Release date and credits

class Credit {
  Credit(this.group, this.role, this.name, this.tracks);
  Credit.fromJson(Map j)
      : group = j['g'] as String,
        role = j['r'] as String,
        name = j['n'] as String,
        tracks = (j['t'] as List).cast<int>();
  final String group, role, name;
  List<int> tracks;
  Map toJson() => {'g': group, 'r': role, 'n': name, 't': tracks};

  int get order => const {'Production': 0, 'Écriture': 1, 'Musiciens': 2, 'Son': 3, 'Pochette': 4}[group] ?? 5;

  /// Group and role are saved in French (.albums-infos.json cache): translated here for display.
  String get groupLabel => switch (group) {
        'Production' => tr.creditGroupProduction,
        'Écriture' => tr.creditGroupWriting,
        'Musiciens' => tr.creditGroupMusicians,
        'Son' => tr.creditGroupSound,
        'Pochette' => tr.creditGroupArtwork,
        _ => group,
      };

  String get roleLabel => role.split(', ').map(_roleLabel).join(', ');

  static String _roleLabel(String r) {
    if (r.startsWith('Assistant ')) return tr.creditAssistant(_roleLabel(r.substring(10)));
    if (r.startsWith('Co‑')) return tr.creditCo(_roleLabel(r.substring(3)));
    return switch (r) {
      'Production' => tr.creditProduction,
      'Production exécutive' => tr.creditExecutiveProduction,
      'Ingénieur du son' => tr.creditEngineer,
      'Enregistrement' => tr.creditRecording,
      'Mixage' => tr.creditMix,
      'Mastering' => tr.creditMastering,
      'Ingénieur audio' => tr.creditAudio,
      'Programmation' => tr.creditProgramming,
      'Instruments' => tr.creditInstruments,
      'Voix' => tr.creditVocals,
      'Interprète' => tr.creditPerformer,
      'Orchestre' => tr.creditOrchestra,
      'Direction' => tr.creditConductor,
      'Composition' => tr.creditComposer,
      'Paroles' => tr.creditLyricist,
      'Écriture' => tr.creditWriter,
      'Arrangements' => tr.creditArranger,
      'Orchestration' => tr.creditOrchestrator,
      'Direction artistique' => tr.creditArtDirection,
      'Design' => tr.creditDesign,
      'Photographie' => tr.creditPhotography,
      'Illustration' => tr.creditIllustration,
      _ => appLocale.languageCode == 'fr' ? r : AlbumFactsStore.instrumentInEnglish(r),
    };
  }

  String? get tracksText {
    if (tracks.isEmpty) return null;
    if (tracks.length == 1) return tr.creditTrack(tracks.first);
    if (tracks.length > 6) return tr.creditTrackCount(tracks.length);
    return tr.creditTracks(tracks.sublist(0, tracks.length - 1).join(', '), tracks.last);
  }
}

class AlbumFacts {
  AlbumFacts({this.releaseDate, this.label, this.mbid, List<Credit>? credits, DateTime? fetched})
      : credits = credits ?? [],
        fetched = fetched ?? DateTime.now();
  AlbumFacts.fromJson(Map j)
      : releaseDate = j['date'] as String?,
        label = j['label'] as String?,
        mbid = j['mbid'] as String?,
        credits = (j['credits'] as List? ?? []).map((c) => Credit.fromJson(c as Map)).toList(),
        fetched = DateTime.tryParse(j['fetched'] as String? ?? '') ?? DateTime.now();
  String? releaseDate, label, mbid;
  List<Credit> credits;
  DateTime fetched;
  Map toJson() => {'date': releaseDate, 'label': label, 'mbid': mbid, 'credits': credits.map((c) => c.toJson()).toList(), 'fetched': fetched.toIso8601String()};

  String? get year => releaseDate == null || releaseDate!.length < 4 ? null : releaseDate!.substring(0, 4);

  String? get releaseText {
    final d = releaseDate;
    if (d == null || d.isEmpty) return null;
    final date = DateTime.tryParse(d.length >= 10 ? d.substring(0, 10) : '');
    if (date == null) return year;
    return DateFormat.yMMMMd().format(date);
  }
}

final albumFacts = AlbumFactsStore();

class AlbumFactsStore extends ChangeNotifier {
  final Map<String, AlbumFacts> facts = {};
  final Set<String> _loading = {};
  bool _loaded = false;

  File get _file => File('${dataFolder.path}${Platform.pathSeparator}.albums-infos.json');

  static String key(String artist, String title) => '${normalize(artist)}|${normalize(title)}';

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      (jsonDecode(_file.readAsStringSync()) as Map).forEach((k, v) => facts[k as String] = AlbumFacts.fromJson(v as Map));
    } catch (_) {}
  }

  AlbumFacts? get(String artist, String title) {
    _ensureLoaded();
    return facts[key(artist, title)];
  }

  Future<void> load(String artist, String title) async {
    _ensureLoaded();
    final k = key(artist, title);
    final f = facts[k];
    if (f != null && (f.mbid != null || DateTime.now().difference(f.fetched).inDays < 7)) return;
    if (!_loading.add(k)) return;
    facts[k] = await _fetch(artist, title);
    _loading.remove(k);
    notifyListeners();
    try {
      _file.writeAsStringSync(jsonEncode(facts.map((k, v) => MapEntry(k, v.toJson()))));
    } catch (_) {}
  }

  static Future<AlbumFacts> _fetch(String artist, String title) async {
    final a = NameCleaner.artist(artist), t = NameCleaner.album(title);
    final out = AlbumFacts();
    final releases = await MusicBrainz.searchReleases(a, t, 8);
    final good = releases.where((r) => r.score >= 80 && sameTitle(r.title, t)).toList();
    final byDate = [...good]..sort((x, y) => (x.date.isEmpty ? '9999' : x.date).compareTo(y.date.isEmpty ? '9999' : y.date));
    out.releaseDate = byDate.firstOrNull?.date;
    good.sort((x, y) => y.score.compareTo(x.score));
    for (final r in good.take(3)) {
      final json = await MusicBrainz.lookup(r.id);
      if (json == null) continue;
      final credits = _parse(json);
      if (out.mbid == null || credits.isNotEmpty) {
        out.mbid = r.id;
        final labels = json['label-info'];
        if (labels is List && labels.isNotEmpty && labels.first is Map && labels.first['label'] is Map) out.label = labels.first['label']['name'] as String?;
        final first = json['release-group'] is Map ? json['release-group']['first-release-date'] as String? : null;
        if (first != null && first.isNotEmpty) out.releaseDate = first;
      }
      if (credits.isNotEmpty) {
        out.credits = credits;
        break;
      }
    }
    if (out.releaseDate == null || out.releaseDate!.isEmpty) {
      final c = (await CoverSearch.apple(a, t)).where((c) => sameTitle(c.title, t)).firstOrNull;
      if (c != null && c.year.isNotEmpty) out.releaseDate = c.year;
    }
    return out;
  }

  static List<Credit> _parse(Map json) {
    final map = <String, Credit>{};
    var count = 0;
    void add(Map rel, int? track) {
      final type = rel['type'] as String?;
      final name = rel['artist'] is Map ? rel['artist']['name'] as String? : null;
      if (type == null || name == null) return;
      final role = _translate(type, (rel['attributes'] as List? ?? []).cast<String>());
      if (role == null) return;
      final c = map.putIfAbsent('${role.$1}${role.$2}$name', () => Credit(role.$1, role.$2, name, []));
      if (track == null) {
        c.tracks = [-1];
      } else if (!c.tracks.contains(track)) {
        c.tracks.add(track);
      }
    }

    for (final rel in (json['relations'] as List? ?? []).whereType<Map>()) {
      add(rel, null);
    }
    for (final medium in (json['media'] as List? ?? []).whereType<Map>()) {
      for (final track in (medium['tracks'] as List? ?? []).whereType<Map>()) {
        count++;
        final rec = track['recording'];
        if (rec is! Map) continue;
        for (final rel in (rec['relations'] as List? ?? []).whereType<Map>()) {
          if (rel['target-type'] == 'work' && rel['work'] is Map) {
            for (final w in (rel['work']['relations'] as List? ?? []).whereType<Map>()) {
              add(w, count);
            }
          } else {
            add(rel, count);
          }
        }
      }
    }
    final list = map.values.map((c) {
      if (c.tracks.contains(-1) || (count > 1 && c.tracks.length == count)) {
        c.tracks = [];
      } else {
        c.tracks.sort();
      }
      return c;
    }).toList();
    list.sort((a, b) {
      final o = a.order.compareTo(b.order);
      if (o != 0) return o;
      final w = (a.tracks.isEmpty ? 0 : 1).compareTo(b.tracks.isEmpty ? 0 : 1);
      if (w != 0) return w;
      final n = b.tracks.length.compareTo(a.tracks.length);
      return n != 0 ? n : a.name.compareTo(b.name);
    });
    return list;
  }

  static (String, String)? _translate(String type, List<String> attributes) {
    final attr = attributes.where((a) => !const ['additional', 'guest', 'solo', 'co', 'assistant', 'executive'].contains(a)).toList();
    final prefix = attributes.contains('assistant') ? 'Assistant ' : attributes.contains('co') ? 'Co‑' : '';
    switch (type) {
      case 'producer':
        return ('Production', attributes.contains('executive') ? 'Production exécutive' : '${prefix}Production');
      case 'engineer':
        return ('Son', '${prefix}Ingénieur du son');
      case 'recording':
        return ('Son', 'Enregistrement');
      case 'mix':
        return ('Son', '${prefix}Mixage');
      case 'mastering':
        return ('Son', 'Mastering');
      case 'audio':
        return ('Son', 'Ingénieur audio');
      case 'programming':
        return ('Musiciens', 'Programmation');
      case 'instrument':
        return ('Musiciens', attr.isEmpty ? 'Instruments' : attr.map(_instrument).join(', '));
      case 'vocal':
        return ('Musiciens', attr.isEmpty ? 'Voix' : attr.map(_instrument).join(', '));
      case 'performer':
        return ('Musiciens', 'Interprète');
      case 'performing orchestra':
        return ('Musiciens', 'Orchestre');
      case 'conductor':
        return ('Musiciens', 'Direction');
      case 'composer':
        return ('Écriture', 'Composition');
      case 'lyricist':
        return ('Écriture', 'Paroles');
      case 'writer':
        return ('Écriture', 'Écriture');
      case 'arranger':
      case 'instrument arranger':
      case 'vocal arranger':
        return ('Écriture', 'Arrangements');
      case 'orchestrator':
        return ('Écriture', 'Orchestration');
      case 'art direction':
        return ('Pochette', 'Direction artistique');
      case 'design':
      case 'design/illustration':
      case 'graphic design':
        return ('Pochette', 'Design');
      case 'photography':
        return ('Pochette', 'Photographie');
      case 'illustration':
        return ('Pochette', 'Illustration');
    }
    return null;
  }

  /// English name (MusicBrainz's) of an instrument saved in French.
  static String instrumentInEnglish(String french) => _english[french] ?? french;
  static final _english = {for (final e in _french.entries) e.value: e.key};

  static String _instrument(String s) => _french[s] ?? s;

  static const _french = {
        'guitar': 'guitare', 'electric guitar': 'guitare électrique', 'acoustic guitar': 'guitare acoustique', 'bass guitar': 'basse',
        'electric bass guitar': 'basse électrique', 'double bass': 'contrebasse', 'bass': 'basse', 'drums (drum set)': 'batterie', 'drums': 'batterie',
        'percussion': 'percussions', 'keyboard': 'claviers', 'synthesizer': 'synthétiseur', 'organ': 'orgue', 'trumpet': 'trompette', 'flute': 'flûte',
        'clarinet': 'clarinette', 'violin': 'violon', 'viola': 'alto', 'cello': 'violoncelle', 'strings': 'cordes', 'horn': 'cor', 'harp': 'harpe',
        'lead vocals': 'chant principal', 'background vocals': 'chœurs', 'choir vocals': 'chœur', 'vocals': 'voix', 'turntable(s)': 'platines',
        'drum machine': 'boîte à rythmes', 'accordion': 'accordéon', 'tenor saxophone': 'saxophone ténor', 'alto saxophone': 'saxophone alto',
      };
}

// MARK: Saving a cover in the album folder

Future<bool> saveCover(String imageUrl, FolderAlbum a, {required bool toFolder}) async {
  var shown = imageUrl;
  if (toFolder) {
    try {
      final res = await http.get(Uri.parse(imageUrl)).timeout(const Duration(seconds: 30));
      if (res.statusCode >= 400 || res.bodyBytes.isEmpty) return false;
      final dest = FolderLibrary.join(a.path, 'cover.jpg');
      if (FolderLibrary.isRemote(a.path)) {
        final put = await http.put(Uri.parse(dest), headers: {...?nextcloud.headersFor(dest), 'Content-Type': 'image/jpeg'}, body: res.bodyBytes);
        if (put.statusCode >= 300) return false;
      } else {
        await File(dest).writeAsBytes(res.bodyBytes, flush: true);
      }
      shown = dest;
      PaintingBinding.instance.imageCache.clear();
    } catch (_) {
      return false;
    }
  }
  folders.setCoverOverride(a.path, shown);
  return true;
}

/// An image picked on the disk becomes the album's cover: copied as cover.jpg (or .png) into the album folder
/// when asked and possible, otherwise kept in Player's own covers.
Future<bool> saveCoverFile(String file, FolderAlbum a, {required bool toFolder}) async {
  final ext = file.split('.').last.toLowerCase();
  if (!['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'].contains(ext)) return false;
  if (toFolder && !FolderLibrary.isRemote(a.path)) {
    try {
      final dest = FolderLibrary.join(a.path, ext == 'png' ? 'cover.png' : 'cover.jpg');
      if (ext == 'png' || ext == 'jpg' || ext == 'jpeg') {
        await File(file).copy(dest);
        PaintingBinding.instance.imageCache.clear();
        folders.setCoverOverride(a.path, dest);
        return true;
      }
    } catch (_) {
      // Read-only folder: falls back to Player's own covers below.
    }
  }
  final stored = await PodcastArt.store(file);
  if (stored == null) return false;
  folders.setCoverOverride(a.path, stored);
  return true;
}

// MARK: Screens

/// Album release and credits, below the track list.
class CreditsSection extends StatefulWidget {
  const CreditsSection({super.key, required this.artist, required this.title});
  final String artist, title;

  @override
  State<CreditsSection> createState() => _CreditsSectionState();
}

class _CreditsSectionState extends State<CreditsSection> {
  bool _all = false;

  @override
  void initState() {
    super.initState();
    albumFacts.load(widget.artist, widget.title);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: albumFacts,
      builder: (context, _) {
        final f = albumFacts.get(widget.artist, widget.title);
        final children = <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Text(tr.credits, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          ),
        ];
        if (f == null) {
          children.add(ListTile(
              leading: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
              title: Text(tr.searchingCredits)));
        } else {
          if (f.releaseText != null) children.add(ListTile(leading: const Icon(Icons.event), title: Text(tr.release), trailing: Text(f.releaseText!)));
          if (f.label != null) children.add(ListTile(leading: const Icon(Icons.account_balance_outlined), title: Text(tr.label), trailing: Text(f.label!)));
          if (f.credits.isEmpty) {
            children.add(Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                  f.mbid == null
                      ? tr.albumNotFoundMb
                      : tr.noCreditsYet,
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ));
          } else {
            final visible = _all ? f.credits : f.credits.take(12).toList();
            String? group;
            for (final c in visible) {
              if (c.group != group) {
                group = c.group;
                children.add(Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                  child: Text(c.groupLabel.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: scheme.onSurfaceVariant)),
                ));
              }
              final label = c.roleLabel, role = label[0].toUpperCase() + label.substring(1);
              children.add(ListTile(
                leading: CircleAvatar(
                  backgroundColor: tintFor(c.name),
                  child: Text(Art.initials(c.name), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                ),
                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text([role, c.tracksText].whereType<String>().join(' · ')),
              ));
            }
            if (!_all && f.credits.length > 12) {
              children.add(TextButton(onPressed: () => setState(() => _all = true), child: Text(tr.seeAllCredits(f.credits.length))));
            }
          }
          if (f.mbid != null) {
            children.add(TextButton.icon(
              onPressed: () => openLink(Uri.parse('https://musicbrainz.org/release/${f.mbid}')),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(tr.seeOnMusicBrainz),
            ));
          }
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
      },
    );
  }
}

/// Manual choice of the cover among Apple Music, Deezer and MusicBrainz.
class CoverPickerPage extends StatefulWidget {
  const CoverPickerPage({super.key, required this.album});
  final FolderAlbum album;

  @override
  State<CoverPickerPage> createState() => _CoverPickerPageState();
}

class _CoverPickerPageState extends State<CoverPickerPage> {
  List<CoverCandidate>? _list;
  bool _save = prefs.getBool('cover-save-to-folder') ?? true;
  String? _saving;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search(null);
  }

  Future<void> _search(String? q) async {
    setState(() => _list = null);
    final l = q == null || q.trim().isEmpty ? await CoverSearch.candidates(widget.album.artist, widget.album.title) : await CoverSearch.candidates('', q);
    if (mounted) setState(() => _list = l);
  }

  Future<void> _choose(CoverCandidate c) async {
    setState(() {
      _saving = c.image;
      _error = null;
    });
    final ok = await saveCover(c.image, widget.album, toFolder: _save);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = null;
        _error = tr.coverSaveFailed;
      });
    }
  }

  Future<void> _fromDevice() async {
    final files = await pickFiles();
    if (files.isEmpty) return;
    final ok = await saveCoverFile(files.first, widget.album, toFolder: _save);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _error = tr.imageUnusable);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr.chooseCover)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Art(url: folders.cover(widget.album.path), label: widget.album.title, size: 64, radius: 10, icon: Icons.album),
          const SizedBox(width: 14),
          Expanded(
            child: Text([widget.album.title, widget.album.artist].where((s) => s.isNotEmpty).join(' · '),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ]),
        const SizedBox(height: 14),
        SearchBar(hintText: tr.artistAndAlbum, leading: const Icon(Icons.search), onSubmitted: _search),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: _fromDevice, icon: const Icon(Icons.image_outlined), label: Text(tr.imageFromDevice)),
        ]),
        SwitchListTile(
          value: _save,
          onChanged: (v) {
            prefs.setBool('cover-save-to-folder', v);
            setState(() => _save = v);
          },
          title: Text(tr.saveInAlbumFolder),
          subtitle: Text(tr.saveInAlbumFolderHelp),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: scheme.error))),
        if (_list == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else if (_list!.isEmpty)
          Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(tr.noCoverFound)))
        else
          GridView.extent(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            maxCrossAxisExtent: 170,
            mainAxisSpacing: 14,
            crossAxisSpacing: 12,
            childAspectRatio: 0.68,
            children: [
              for (final c in _list!)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _saving == null ? () => _choose(c) : null,
                  child: LayoutBuilder(
                    builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Stack(alignment: Alignment.center, children: [
                        Art(url: c.thumb, label: c.title, size: box.maxWidth, radius: 10),
                        if (_saving == c.image) const CircularProgressIndicator(),
                      ]),
                      const SizedBox(height: 4),
                      Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      Text([c.artist, c.year].where((s) => s.isNotEmpty).join(' · '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      Text(c.source, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: scheme.primary)),
                    ]),
                  ),
                ),
            ],
          ),
      ]),
    );
  }
}

// MARK: Podcast covers

/// Podcast covers found online: the Apple Podcasts directory first, then Deezer.
/// Two free sources with no key; large images are requested directly (1400 px at Apple).
class PodcastArt {
  static Future<List<CoverCandidate>> candidates(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final r = await Future.wait([apple(q), deezer(q)]);
    final seen = <String>{};
    return [for (final l in r) ...l].where((c) => seen.add(c.image)).toList();
  }

  /// The best image found automatically: a matching name, Apple then Deezer.
  static Future<String?> best(String title) async {
    for (final source in [apple, deezer]) {
      final hit = (await source(title)).where((c) => sameTitle(c.title, title)).firstOrNull;
      if (hit != null) return hit.image;
    }
    return null;
  }

  /// Apple images exist in several sizes: just change "600x600bb" in the URL.
  static String sized(String url, int side) =>
      url.replaceFirst(RegExp(r'/\d+x\d+(bb)?\.(jpg|png|webp)$'), '/${side}x${side}bb.jpg');

  static Future<List<CoverCandidate>> apple(String q) async {
    final uri = Uri.https('itunes.apple.com', '/search', {'term': q, 'media': 'podcast', 'country': 'fr', 'limit': '12'});
    final json = await Net.getJson(uri.toString());
    final list = json is Map ? json['results'] : null;
    if (list is! List) return [];
    return [
      for (final r in list.whereType<Map>())
        if ((r['artworkUrl600'] ?? r['artworkUrl100']) is String)
          CoverCandidate(sized((r['artworkUrl600'] ?? r['artworkUrl100']) as String, 1400), sized((r['artworkUrl600'] ?? r['artworkUrl100']) as String, 300),
              'Apple Podcasts', r['collectionName'] as String? ?? '', r['artistName'] as String? ?? '', ''),
    ];
  }

  static Future<List<CoverCandidate>> deezer(String q) async {
    final json = await Net.getJson(Uri.https('api.deezer.com', '/search/podcast', {'q': q, 'limit': '8'}).toString());
    final list = json is Map ? json['data'] : null;
    if (list is! List) return [];
    return [
      for (final r in list.whereType<Map>())
        if (((r['picture_xl'] ?? r['picture_big']) as String? ?? '').isNotEmpty)
          CoverCandidate((r['picture_xl'] ?? r['picture_big']) as String, r['picture_medium'] as String? ?? (r['picture_xl'] ?? r['picture_big']) as String,
              'Deezer', r['title'] as String? ?? '', '', ''),
    ];
  }

  /// Copies an image picked on the device into Player's custom covers.
  static Future<String?> store(String path) async {
    final ext = path.split('.').last.toLowerCase();
    if (!['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic'].contains(ext)) return null;
    final sep = Platform.pathSeparator;
    final folder = Directory('${dataFolder.path}${sep}Pochettes perso');
    await folder.create(recursive: true);
    final dest = '${folder.path}$sep${DateTime.now().microsecondsSinceEpoch}.$ext';
    try {
      await File(path).copy(dest);
      return dest;
    } catch (_) {
      return null;
    }
  }
}

/// "Change the cover" of a podcast: Apple Podcasts and Deezer, an image from the device, or the feed's image.
class PodcastCoverPage extends StatefulWidget {
  const PodcastCoverPage({super.key, required this.podcast});
  final Podcast podcast;

  @override
  State<PodcastCoverPage> createState() => _PodcastCoverPageState();
}

class _PodcastCoverPageState extends State<PodcastCoverPage> {
  List<CoverCandidate>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search(widget.podcast.title);
  }

  Future<void> _search(String q) async {
    setState(() => _list = null);
    final l = await PodcastArt.candidates(q.trim().isEmpty ? widget.podcast.title : q);
    if (mounted) setState(() => _list = l);
  }

  void _use(String? image) {
    podcasts.setArtwork(widget.podcast, image);
    Navigator.pop(context);
  }

  Future<void> _fromDevice() async {
    final files = await pickFiles();
    if (files.isEmpty) return;
    final stored = await PodcastArt.store(files.first);
    if (!mounted) return;
    if (stored == null) {
      setState(() => _error = tr.imageUnusable);
    } else {
      _use(stored);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = podcasts.find(widget.podcast.feedUrl) ?? widget.podcast;
    final own = podcasts.hasOwnArtwork(p);
    return Scaffold(
      appBar: AppBar(title: Text(tr.changeCover)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Art(url: p.artwork, label: p.title, size: 64, radius: 10, icon: Icons.mic),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(own ? tr.coverChosenForPlayer : tr.coverFromFeed, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        SearchBar(hintText: tr.podcastName, leading: const Icon(Icons.search), onSubmitted: _search),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: _fromDevice, icon: const Icon(Icons.image_outlined), label: Text(tr.imageFromDevice)),
          if (own) OutlinedButton.icon(onPressed: () => _use(null), icon: const Icon(Icons.undo), label: Text(tr.imageFromFeed)),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: scheme.error))),
        const SizedBox(height: 8),
        if (_list == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else if (_list!.isEmpty)
          Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(tr.noImageFound)))
        else
          GridView.extent(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            maxCrossAxisExtent: 170,
            mainAxisSpacing: 14,
            crossAxisSpacing: 12,
            childAspectRatio: 0.72,
            children: [
              for (final c in _list!)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _use(c.image),
                  child: LayoutBuilder(
                    builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Art(url: c.thumb, label: c.title, size: box.maxWidth, radius: 10, icon: Icons.mic),
                      const SizedBox(height: 4),
                      Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      if (c.artist.isNotEmpty)
                        Text(c.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      Text(c.source, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: scheme.primary)),
                    ]),
                  ),
                ),
            ],
          ),
      ]),
    );
  }
}

// MARK: Radio logos

/// Radio logos found online, as on Mac: the radio-browser.info directory, then Apple's
/// podcasts (stations often publish their shows there, with their logo).
class RadioLogoSearch {
  static Future<List<CoverCandidate>> candidates(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final r = await Future.wait([
      RadioBrowser.search(q).then((list) => [
            for (final s in list)
              if (s.favicon.startsWith('http')) CoverCandidate(s.favicon, s.favicon, 'radio-browser', s.name, s.country, ''),
          ]).catchError((_) => <CoverCandidate>[]),
      PodcastArt.apple(q).catchError((_) => <CoverCandidate>[]),
    ]);
    final seen = <String>{};
    return [for (final l in r) ...l].where((c) => seen.add(c.image)).toList();
  }
}

/// Choose a station's logo: online search, image from the device, or remove the logo.
/// Returns the chosen URL ('' to remove), or null if cancelled.
class RadioLogoPage extends StatefulWidget {
  const RadioLogoPage({super.key, required this.name, this.current = ''});
  final String name, current;

  @override
  State<RadioLogoPage> createState() => _RadioLogoPageState();
}

class _RadioLogoPageState extends State<RadioLogoPage> {
  List<CoverCandidate>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search(widget.name);
  }

  Future<void> _search(String q) async {
    setState(() => _list = null);
    final l = await RadioLogoSearch.candidates(q.trim().isEmpty ? widget.name : q);
    if (mounted) setState(() => _list = l);
  }

  Future<void> _fromDevice() async {
    final files = await pickFiles();
    if (files.isEmpty) return;
    final stored = await PodcastArt.store(files.first);
    if (!mounted) return;
    if (stored == null) {
      setState(() => _error = tr.imageUnusable);
    } else {
      Navigator.pop(context, stored);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr.changeLogo)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Art(url: widget.current, label: widget.name, size: 64, radius: 10, icon: Icons.radio),
          const SizedBox(width: 14),
          Expanded(child: Text(widget.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        ]),
        const SizedBox(height: 14),
        SearchBar(hintText: tr.radioName, leading: const Icon(Icons.search), onSubmitted: _search),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: _fromDevice, icon: const Icon(Icons.image_outlined), label: Text(tr.imageFromDevice)),
          if (widget.current.isNotEmpty)
            OutlinedButton.icon(onPressed: () => Navigator.pop(context, ''), icon: const Icon(Icons.hide_image_outlined), label: Text(tr.removeLogo)),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: scheme.error))),
        const SizedBox(height: 8),
        if (_list == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else if (_list!.isEmpty)
          Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(tr.noImageFound)))
        else
          GridView.extent(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            maxCrossAxisExtent: 150,
            mainAxisSpacing: 14,
            crossAxisSpacing: 12,
            childAspectRatio: 0.72,
            children: [
              for (final c in _list!)
                Semantics(
                  button: true,
                  label: '${c.title}, ${c.source}',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => Navigator.pop(context, c.image),
                    child: LayoutBuilder(
                      builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Art(url: c.thumb, label: c.title, size: box.maxWidth, radius: 10, icon: Icons.radio),
                        const SizedBox(height: 4),
                        Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        Text(c.source, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: scheme.primary)),
                      ]),
                    ),
                  ),
                ),
            ],
          ),
      ]),
    );
  }
}
