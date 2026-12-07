// Les radios et les podcasts de l'utilisateur, enregistrés dans un dossier « Player »
// (Documents sur Windows et Linux, dossier de l'app sur Android), aux mêmes formats que Player Mac.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n/l10n.dart';
import 'models.dart';
import 'music_info.dart' show PodcastArt;
import 'notify.dart';
import 'offline.dart';
import 'player.dart';

late SharedPreferences prefs;
late Directory dataFolder;

Future<void> initStorage() async {
  prefs = await SharedPreferences.getInstance();
  final docs = await _documentsFolder();
  dataFolder = Directory('${docs.path}${Platform.pathSeparator}Player');
  await dataFolder.create(recursive: true);
}

/// Tout premier lancement : copie la sélection de radios et de podcasts par défaut
/// (assets/defaults), une seule fois, et seulement si l'appareil n'a encore ni radios ni podcasts.
/// Jamais par-dessus des données existantes ; chacun la modifie ensuite à son goût.
Future<void> installDefaultSelection() async {
  const key = 'selection-par-defaut-traitee';
  if (prefs.getBool(key) ?? false) return;
  await prefs.setBool(key, true);
  final sep = Platform.pathSeparator;
  final radios = File('${dataFolder.path}${sep}radios.xspf');
  final podcasts = File('${dataFolder.path}${sep}podcasts.opml');
  if (await radios.exists() || await podcasts.exists()) return;
  try {
    await radios.writeAsString(await rootBundle.loadString('assets/defaults/radios.xspf'));
    await podcasts.writeAsString(await rootBundle.loadString('assets/defaults/podcasts.opml'));
  } catch (_) {
    if (await radios.exists()) await radios.delete();
    if (await podcasts.exists()) await podcasts.delete();
  }
}

/// Réglages > « Ajouter la sélection Player » : ajoute les radios et les podcasts de la sélection
/// par défaut qui manquent, sans rien retirer ni modifier. Rend le nombre de radios et de podcasts ajoutés.
Future<(int, int)> addDefaultSelection() async {
  var radios = 0;
  for (final s in Playlists.parseXspf(await rootBundle.loadString('assets/defaults/radios.xspf'))) {
    if (!stations.contains(s.url)) {
      stations.list.add(s);
      radios++;
    }
  }
  if (radios > 0) stations._save();
  var added = 0;
  for (final p in Feeds.parseOpml(await rootBundle.loadString('assets/defaults/podcasts.opml'))) {
    if (!podcasts.isSubscribed(p.feedUrl)) {
      podcasts.list.add(p);
      added++;
    }
  }
  if (added > 0) {
    podcasts._save();
    unawaited(podcasts.refresh());
  }
  return (radios, added);
}

/// Le dossier Documents ; sous Linux, il peut manquer (pas de dossier XDG « Documents ») :
/// on se rabat alors sur ~/Documents s'il existe, sinon sur ~/.local/share.
Future<Directory> _documentsFolder() async {
  try {
    return await getApplicationDocumentsDirectory();
  } catch (_) {
    if (!Platform.isLinux) rethrow;
    final home = Platform.environment['HOME'];
    if (home != null && Directory('$home/Documents').existsSync()) {
      return Directory('$home/Documents');
    }
    return getApplicationSupportDirectory();
  }
}

final stations = StationStore();
final podcasts = PodcastStore();

class StationStore extends ChangeNotifier {
  List<Station> list = [];
  /// Radios favorites, dans l'ordre choisi.
  List<String> favorites = [];
  String _title = 'Mes radios';

  File get file => File('${dataFolder.path}${Platform.pathSeparator}radios.xspf');

  List<String> get groups {
    final seen = <String>[];
    for (final s in list) {
      if (!seen.contains(s.group)) seen.add(s.group);
    }
    return seen;
  }

  List<Station> get favoriteStations =>
      [for (final url in favorites) ...list.where((s) => s.url == url)];
  bool contains(String url) => list.any((s) => s.url == url);
  bool isFavorite(Station s) => favorites.contains(s.url);

  Future<void> load() async {
    favorites = prefs.getStringList('favorites') ?? [];
    if (await file.exists()) {
      final text = await file.readAsString();
      final seen = <String>{};
      list = Playlists.parseXspf(text).where((s) => seen.add(s.url)).toList();
      _title = Playlists.xspfTitle(text) ?? _title;
    }
    notifyListeners();
  }

  void add(Station s) {
    list.removeWhere((x) => x.url == s.url);
    list.add(s);
    _save();
  }

  void update(Station old, Station fresh) {
    final i = list.indexWhere((x) => x.url == old.url);
    if (i < 0) return add(fresh);
    list[i] = fresh;
    final f = favorites.indexOf(old.url);
    if (old.url != fresh.url && f >= 0) {
      favorites[f] = fresh.url;
      _saveFavorites();
    }
    _save();
  }

  void delete(Station s) {
    list.removeWhere((x) => x.url == s.url);
    if (favorites.remove(s.url)) _saveFavorites();
    _save();
  }

  void toggleFavorite(Station s) {
    if (!favorites.remove(s.url)) favorites.add(s.url);
    _saveFavorites();
    notifyListeners();
  }

  /// Réordonner les favoris (glisser dans la liste).
  void moveFavorite(int oldIndex, int newIndex) {
    final urls = favoriteStations.map((s) => s.url).toList();
    if (newIndex > oldIndex) newIndex -= 1;
    urls.insert(newIndex, urls.removeAt(oldIndex));
    favorites = urls;
    _saveFavorites();
    notifyListeners();
  }

  /// Importe des playlists (.xspf de VLC ou de Player Mac, .m3u, .m3u8). Renvoie le nombre de radios ajoutées.
  Future<int> importFiles(List<String> paths) async {
    var added = 0;
    for (final path in paths) {
      String text;
      try {
        text = await File(path).readAsString();
      } catch (_) {
        try {
          text = String.fromCharCodes(await File(path).readAsBytes());
        } catch (_) {
          continue;
        }
      }
      final found = path.toLowerCase().endsWith('.xspf') || text.contains('<playlist')
          ? Playlists.parseXspf(text)
          : Playlists.parseM3u(text);
      for (final s in found) {
        if (!contains(s.url)) {
          list.add(s);
          added++;
        }
      }
    }
    if (added > 0) _save();
    return added;
  }

  void _saveFavorites() => prefs.setStringList('favorites', favorites);

  /// Réécrit la playlist, stations regroupées par catégorie puis style.
  void _save() {
    final ordered = <Station>[];
    for (final g in groups) {
      final inGroup = list.where((s) => s.group == g).toList();
      final styles = <String>[];
      for (final s in inGroup) {
        if (!styles.contains(s.style)) styles.add(s.style);
      }
      for (final st in styles) {
        ordered.addAll(inGroup.where((s) => s.style == st));
      }
    }
    list = ordered;
    file.writeAsStringSync(Playlists.writeXspf(ordered, _title));
    notifyListeners();
  }
}

class PodcastStore extends ChangeNotifier {
  List<Podcast> list = [];
  bool loading = false;

  File get file => File('${dataFolder.path}${Platform.pathSeparator}podcasts.opml');

  List<Episode> get latest {
    final all = [for (final p in list) ...p.episodes.take(5)];
    all.sort((a, b) => (b.date ?? DateTime(1970)).compareTo(a.date ?? DateTime(1970)));
    return all;
  }

  bool isSubscribed(String feedUrl) => list.any((p) => p.feedUrl == feedUrl);
  Podcast? find(String feedUrl) => list.where((p) => p.feedUrl == feedUrl).firstOrNull;

  Future<void> load() async {
    if (await file.exists()) list = Feeds.parseOpml(await file.readAsString()).map(_dressed).toList();
    notifyListeners();
    await refresh();
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    notifyListeners();
    await Future.wait(list.map((p) => _reload(p.feedUrl)));
    loading = false;
    notifyListeners();
    _checkNewEpisodes();
    syncAutoDownloads();
    await _repairArtwork();
  }

  // Pochettes

  Map<String, String> _map(String key) {
    try {
      return Map<String, String>.from(jsonDecode(prefs.getString(key) ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  /// Pochettes choisies à la main, par flux : gardées même quand le flux se met à jour.
  Map<String, String> get customArtwork => _map('podcast-artwork');
  /// Pochettes retrouvées en ligne quand le flux n'en donne pas, ou que son lien ne répond plus.
  Map<String, String> get _foundArtwork => _map('podcast-artwork-found');
  final _checkedArtwork = <String>{};

  bool hasOwnArtwork(Podcast p) => customArtwork.containsKey(p.feedUrl) || _foundArtwork.containsKey(p.feedUrl);

  /// Applique la pochette choisie (ou retrouvée) au podcast et aux épisodes qui reprenaient celle du flux.
  Podcast _dressed(Podcast p) {
    final own = customArtwork[p.feedUrl] ?? _foundArtwork[p.feedUrl];
    if (own == null) return p;
    final original = p.artwork;
    p.artwork = own;
    p.episodes = [for (final e in p.episodes) e.artwork == null || e.artwork == original ? e.withArtwork(own) : e];
    return p;
  }

  /// Pochette choisie à la main ; null revient à l'image du flux.
  void setArtwork(Podcast p, String? url) {
    final custom = customArtwork, found = _foundArtwork;
    if (url == null) {
      custom.remove(p.feedUrl);
      found.remove(p.feedUrl);
      _checkedArtwork.add(p.feedUrl);
    } else {
      custom[p.feedUrl] = url;
    }
    prefs.setString('podcast-artwork', jsonEncode(custom));
    prefs.setString('podcast-artwork-found', jsonEncode(found));
    final x = find(p.feedUrl);
    if (x == null) return;
    if (url != null) {
      _dressed(x);
      notifyListeners();
    } else {
      x.artwork = null;
      notifyListeners();
      _reload(p.feedUrl);
    }
  }

  /// Flux sans image, ou image qui ne répond plus : Player en cherche une dans Apple Podcasts puis Deezer.
  Future<void> _repairArtwork() async {
    for (final p in List.of(list)) {
      if (!p.loaded || hasOwnArtwork(p) || !_checkedArtwork.add(p.feedUrl)) continue;
      final a = p.artwork;
      if (a != null && a.isNotEmpty && (!a.startsWith('http') || await Net.alive(a))) continue;
      final best = await PodcastArt.best(p.title);
      if (best == null) continue;
      final found = _foundArtwork..[p.feedUrl] = best;
      prefs.setString('podcast-artwork-found', jsonEncode(found));
      final x = find(p.feedUrl);
      if (x != null) _dressed(x);
      notifyListeners();
    }
  }

  // Nouveaux épisodes : alertes et téléchargement automatique

  Set<String> get autoDownload => (prefs.getStringList('podcast-autodownload') ?? []).toSet();
  Set<String> get muted => (prefs.getStringList('podcast-muted') ?? []).toSet();
  int get keepCount => prefs.getInt('podcast-keep') ?? 3;
  bool get alerts => prefs.getBool('episode-alerts') ?? true;

  void setAutoDownload(Podcast p, bool on) {
    final set = autoDownload;
    on ? set.add(p.feedUrl) : set.remove(p.feedUrl);
    prefs.setStringList('podcast-autodownload', set.toList());
    syncAutoDownloads();
    notifyListeners();
  }

  void setAlerts(Podcast p, bool on) {
    final set = muted;
    on ? set.remove(p.feedUrl) : set.add(p.feedUrl);
    prefs.setStringList('podcast-muted', set.toList());
    if (on) notifier.ask();
    notifyListeners();
  }

  void setKeepCount(int n) {
    prefs.setInt('podcast-keep', n);
    syncAutoDownloads();
    notifyListeners();
  }

  void setGlobalAlerts(bool on) {
    prefs.setBool('episode-alerts', on);
    if (on) notifier.ask();
    notifyListeners();
  }

  /// Compare les épisodes aux derniers connus. Un podcast tout juste ajouté ne déclenche aucune alerte.
  void _checkNewEpisodes() {
    Map<String, dynamic> known;
    try {
      known = Map<String, dynamic>.from(jsonDecode(prefs.getString('episodes-known') ?? '{}') as Map);
    } catch (_) {
      known = {};
    }
    final muted = this.muted;
    for (final p in list.where((p) => p.loaded && p.episodes.isNotEmpty)) {
      final ids = p.episodes.take(30).map((e) => e.id).toList();
      final before = known[p.feedUrl];
      known[p.feedUrl] = ids;
      if (before is! List) continue;
      final old = before.cast<String>().toSet();
      final fresh = p.episodes.take(5).where((e) => !old.contains(e.id)).take(2);
      if (!alerts || muted.contains(p.feedUrl)) continue;
      for (final e in fresh) {
        notifier.show(p.title, tr.newEpisode(e.title), payload: 'episode|${p.feedUrl}|${e.id}');
      }
    }
    known.removeWhere((k, _) => !isSubscribed(k));
    prefs.setString('episodes-known', jsonEncode(known));
  }

  /// Garde sur l'appareil les derniers épisodes non écoutés des podcasts en téléchargement automatique,
  /// et retire ceux qui ont été écoutés.
  void syncAutoDownloads() {
    final auto = autoDownload;
    for (final p in list.where((p) => auto.contains(p.feedUrl) && p.loaded)) {
      final wanted = p.episodes.where((e) => !EpisodeProgress.isPlayed(e.id)).take(keepCount).toList();
      downloads.download(wanted.map(Media.episode).toList());
      final keep = wanted.map((e) => e.id).toSet();
      downloads.remove(p.episodes.where((e) => !keep.contains(e.id) && EpisodeProgress.isPlayed(e.id) && downloads.isDownloaded(e.id)).map((e) => e.id));
    }
  }

  Future<void> _reload(String feedUrl) async {
    final p = find(feedUrl);
    if (p == null) return;
    final fresh = await Feeds.load(p);
    final i = list.indexWhere((x) => x.feedUrl == feedUrl);
    if (fresh != null && i >= 0) {
      list[i] = _dressed(fresh);
      notifyListeners();
    }
  }

  Future<void> subscribe(String title, String feedUrl, String? artwork) async {
    if (isSubscribed(feedUrl)) return;
    list.add(Podcast(title: title, feedUrl: feedUrl, artwork: artwork));
    _save();
    await _reload(feedUrl);
    await _repairArtwork();
  }

  // Thématiques

  Map<String, String> get themeOverrides {
    try {
      return Map<String, String>.from(jsonDecode(prefs.getString('podcast-themes') ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  /// Thématique d'un podcast : celle choisie à la main, sinon celle du flux (traduite), sinon « Autres ».
  String theme(Podcast p) {
    final o = themeOverrides[p.feedUrl];
    if (o != null && o.isNotEmpty) return o;
    final c = p.category;
    if (c != null && c.isNotEmpty) return translate(c);
    return p.loaded ? 'Autres' : '…';
  }

  void setTheme(Podcast p, String? theme) {
    final o = themeOverrides;
    if (theme == null || theme.trim().isEmpty) {
      o.remove(p.feedUrl);
    } else {
      o[p.feedUrl] = theme.trim();
    }
    prefs.setString('podcast-themes', jsonEncode(o));
    notifyListeners();
  }

  /// Thématiques présentes, « Autres » à la fin.
  List<String> get themes {
    final all = list.map(theme).where((t) => t != '…').toSet().toList();
    all.sort((a, b) {
      if (a == 'Autres') return 1;
      if (b == 'Autres') return -1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
    return all;
  }

  static const _french = {
    'Arts': 'Arts', 'Business': 'Économie', 'Comedy': 'Humour', 'Education': 'Éducation', 'Fiction': 'Fiction',
    'Government': 'Politique', 'Health & Fitness': 'Santé et forme', 'History': 'Histoire',
    'Kids & Family': 'Enfants et famille', 'Leisure': 'Loisirs', 'Music': 'Musique', 'News': 'Actualités',
    'Religion & Spirituality': 'Religion et spiritualité', 'Science': 'Sciences', 'Society & Culture': 'Société et culture',
    'Sports': 'Sport', 'Technology': 'Tech', 'True Crime': 'Faits divers', 'TV & Film': 'Cinéma et séries',
    'Video Games': 'Jeux vidéo', 'Games & Hobbies': 'Loisirs',
  };

  static String translate(String c) {
    final clean = c.replaceAll('&amp;', '&');
    return _french[clean] ?? clean;
  }

  static const suggestedThemes = ['Actualités', 'Tech', 'Musique', 'Culture', 'Humour', 'Sciences', 'Histoire',
      'Économie', 'Sport', 'Société et culture', 'Cinéma et séries', 'Jeux vidéo', 'Faits divers'];

  void unsubscribe(Podcast p) {
    list.removeWhere((x) => x.feedUrl == p.feedUrl);
    _save();
  }

  Future<int> importOpml(List<String> paths) async {
    var added = 0;
    for (final path in paths) {
      try {
        for (final p in Feeds.parseOpml(await File(path).readAsString())) {
          if (!isSubscribed(p.feedUrl)) {
            list.add(p);
            added++;
          }
        }
      } catch (_) {}
    }
    if (added > 0) {
      _save();
      await refresh();
    }
    return added;
  }

  void _save() {
    file.writeAsStringSync(Feeds.writeOpml(list));
    notifyListeners();
  }
}

/// Prévient les écrans quand un épisode avance ou change d'état (écouté, non écouté).
final progressSignal = ValueNotifier<int>(0);

/// Position de lecture des épisodes, pour reprendre là où on s'était arrêté
/// et savoir lesquels sont déjà écoutés, comme dans l'app Podcasts.
class EpisodeProgress {
  static const _key = 'episode-progress';
  static Map<String, List<int>>? _cache;

  static Map<String, List<int>> get _all {
    if (_cache != null) return _cache!;
    final raw = prefs.getStringList(_key) ?? [];
    final out = <String, List<int>>{};
    for (final line in raw) {
      final parts = line.split('\u0001');
      if (parts.length == 3) out[parts[0]] = [int.tryParse(parts[1]) ?? 0, int.tryParse(parts[2]) ?? 0];
    }
    return _cache = out;
  }

  static void _write(Map<String, List<int>> all) {
    _cache = all;
    prefs.setStringList(_key, [for (final e in all.entries) '${e.key}\u0001${e.value[0]}\u0001${e.value[1]}']);
    progressSignal.value++;
  }

  static Duration? position(String id) {
    final v = _all[id];
    return v == null || v[1] == -1 ? null : Duration(seconds: v[0]);
  }

  static double? fraction(String id) {
    final v = _all[id];
    if (v == null || v[1] <= 0) return null;
    return (v[0] / v[1]).clamp(0, 1).toDouble();
  }

  /// Temps restant d'un épisode commencé.
  static Duration? remaining(String id) {
    final v = _all[id];
    if (v == null || v[1] <= 0 || v[0] <= 0) return null;
    return Duration(seconds: (v[1] - v[0]).clamp(0, v[1]));
  }

  static bool isPlayed(String id) => _all[id]?[1] == -1;
  static bool isInProgress(String id) => remaining(id) != null && !isPlayed(id);

  static void save(String id, Duration pos, Duration total) {
    // Presque fini : on le considère comme écouté.
    if (total.inSeconds > 0 && pos.inSeconds / total.inSeconds > 0.97) return markPlayed(id);
    final all = Map<String, List<int>>.from(_all);
    all[id] = [pos.inSeconds, total.inSeconds];
    _write(all);
  }

  static void markPlayed(String id) => markPlayedMany([id]);

  static void markPlayedMany(Iterable<String> ids) {
    final all = Map<String, List<int>>.from(_all);
    for (final id in ids) {
      all[id] = [0, -1];
    }
    _write(all);
  }

  static void markUnplayed(String id) {
    final all = Map<String, List<int>>.from(_all);
    all.remove(id);
    _write(all);
  }
}
