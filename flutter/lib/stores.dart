// The user's radio stations and podcasts, saved in a "Player" folder
// (Documents on Windows and Linux, the app's folder on Android), in the same formats as Player for Mac.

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

/// Very first launch: copies the default selection of radio stations and podcasts
/// (assets/defaults), once only, and only if the device has no radio stations and no podcasts yet.
/// Never on top of existing data; everyone then changes it to their liking.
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

/// Settings > "Add the Player selection": adds the radio stations and podcasts from the default
/// selection that are missing, without removing or changing anything. Returns the number of stations and podcasts added.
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

/// The Documents folder; on Linux, it may be missing (no XDG "Documents" folder):
/// we then fall back to ~/Documents if it exists, otherwise to ~/.local/share.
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
  /// Favorite radio stations, in the chosen order.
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

  /// Group given to the stations the user adds.
  static const ownGroup = 'Mes ajouts';

  /// Groups as shown on screen: the user's own additions first. Display only: [groups] also
  /// decides the order in which the playlist is saved, which must not change.
  List<String> get displayGroups {
    final all = groups;
    return [...all.where((g) => g == ownGroup), ...all.where((g) => g != ownGroup)];
  }

  /// Same order for the stations themselves: next/previous and the Retro 2000 list follow the screen.
  List<Station> get displayList =>
      [...list.where((s) => s.group == ownGroup), ...list.where((s) => s.group != ownGroup)];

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

  /// Reorder favorites (drag in the list).
  void moveFavorite(int oldIndex, int newIndex) {
    final urls = favoriteStations.map((s) => s.url).toList();
    if (newIndex > oldIndex) newIndex -= 1;
    urls.insert(newIndex, urls.removeAt(oldIndex));
    favorites = urls;
    _saveFavorites();
    notifyListeners();
  }

  /// Imports playlists (.xspf from VLC or Player for Mac, .m3u, .m3u8). Returns the number of stations added.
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

  /// Rewrites the playlist, with stations grouped by category then genre.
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

  // Covers

  Map<String, String> _map(String key) {
    try {
      return Map<String, String>.from(jsonDecode(prefs.getString(key) ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  /// Covers picked by hand, per feed: kept even when the feed updates.
  Map<String, String> get customArtwork => _map('podcast-artwork');
  /// Covers found online when the feed does not provide one, or its link no longer responds.
  Map<String, String> get _foundArtwork => _map('podcast-artwork-found');
  final _checkedArtwork = <String>{};

  bool hasOwnArtwork(Podcast p) => customArtwork.containsKey(p.feedUrl) || _foundArtwork.containsKey(p.feedUrl);

  /// Applies the chosen (or found) cover to the podcast and to the episodes that used the feed's cover.
  Podcast _dressed(Podcast p) {
    final own = customArtwork[p.feedUrl] ?? _foundArtwork[p.feedUrl];
    if (own == null) return p;
    final original = p.artwork;
    p.artwork = own;
    p.episodes = [for (final e in p.episodes) e.artwork == null || e.artwork == original ? e.withArtwork(own) : e];
    return p;
  }

  /// Cover picked by hand; null goes back to the feed's image.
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

  /// Feed without an image, or an image that no longer responds: Player looks for one in Apple Podcasts then Deezer.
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

  // New episodes: alerts and automatic download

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

  /// Compares the episodes with the last known ones. A podcast that was just added triggers no alert.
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

  /// Keeps on the device the latest unplayed episodes of podcasts set to automatic download,
  /// and removes those that have been played.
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

  // Topics

  Map<String, String> get themeOverrides {
    try {
      return Map<String, String>.from(jsonDecode(prefs.getString('podcast-themes') ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  /// Topic of a podcast: the one picked by hand, otherwise the feed's (translated), otherwise "Autres".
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

  /// Topics present, "Autres" last.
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

/// Notifies the screens when an episode progresses or changes state (played, unplayed).
final progressSignal = ValueNotifier<int>(0);

/// Playback position of episodes, to resume where we left off
/// and know which ones have already been played, as in the Podcasts app.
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

  /// Remaining time of a started episode.
  static Duration? remaining(String id) {
    final v = _all[id];
    if (v == null || v[1] <= 0 || v[0] <= 0) return null;
    return Duration(seconds: (v[1] - v[0]).clamp(0, v[1]));
  }

  static bool isPlayed(String id) => _all[id]?[1] == -1;
  static bool isInProgress(String id) => remaining(id) != null && !isPlayed(id);

  static void save(String id, Duration pos, Duration total) {
    // Almost finished: we consider it played.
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
