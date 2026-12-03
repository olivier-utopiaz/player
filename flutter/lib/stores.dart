// Les radios et les podcasts de l'utilisateur, enregistrés dans un dossier « Player »
// (Documents sur Windows, dossier de l'app sur Android), aux mêmes formats que Player Mac.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

late SharedPreferences prefs;
late Directory dataFolder;

Future<void> initStorage() async {
  prefs = await SharedPreferences.getInstance();
  final docs = await getApplicationDocumentsDirectory();
  dataFolder = Directory('${docs.path}${Platform.pathSeparator}Player');
  await dataFolder.create(recursive: true);
}

final stations = StationStore();
final podcasts = PodcastStore();

class StationStore extends ChangeNotifier {
  List<Station> list = [];
  Set<String> favorites = {};
  String _title = 'Mes radios';

  File get file => File('${dataFolder.path}${Platform.pathSeparator}radios.xspf');

  List<String> get groups {
    final seen = <String>[];
    for (final s in list) {
      if (!seen.contains(s.group)) seen.add(s.group);
    }
    return seen;
  }

  List<Station> get favoriteStations => list.where((s) => favorites.contains(s.url)).toList();
  bool contains(String url) => list.any((s) => s.url == url);
  bool isFavorite(Station s) => favorites.contains(s.url);

  Future<void> load() async {
    favorites = (prefs.getStringList('favorites') ?? []).toSet();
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
    if (old.url != fresh.url && favorites.remove(old.url)) {
      favorites.add(fresh.url);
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

  void _saveFavorites() => prefs.setStringList('favorites', favorites.toList());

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
    if (await file.exists()) list = Feeds.parseOpml(await file.readAsString());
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
  }

  Future<void> _reload(String feedUrl) async {
    final p = find(feedUrl);
    if (p == null) return;
    final fresh = await Feeds.load(p);
    final i = list.indexWhere((x) => x.feedUrl == feedUrl);
    if (fresh != null && i >= 0) {
      list[i] = fresh;
      notifyListeners();
    }
  }

  Future<void> subscribe(String title, String feedUrl, String? artwork) async {
    if (isSubscribed(feedUrl)) return;
    list.add(Podcast(title: title, feedUrl: feedUrl, artwork: artwork));
    _save();
    await _reload(feedUrl);
  }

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

/// Position de lecture des épisodes, pour reprendre là où on s'était arrêté.
class EpisodeProgress {
  static const _key = 'episode-progress';

  static Map<String, List<int>> get _all {
    final raw = prefs.getStringList(_key) ?? [];
    final out = <String, List<int>>{};
    for (final line in raw) {
      final parts = line.split('\u0001');
      if (parts.length == 3) out[parts[0]] = [int.tryParse(parts[1]) ?? 0, int.tryParse(parts[2]) ?? 0];
    }
    return out;
  }

  static void _write(Map<String, List<int>> all) =>
      prefs.setStringList(_key, [for (final e in all.entries) '${e.key}\u0001${e.value[0]}\u0001${e.value[1]}']);

  static Duration? position(String id) {
    final v = _all[id];
    return v == null || v[1] == -1 ? null : Duration(seconds: v[0]);
  }

  static double? fraction(String id) {
    final v = _all[id];
    if (v == null || v[1] <= 0) return null;
    return (v[0] / v[1]).clamp(0, 1).toDouble();
  }

  static bool isPlayed(String id) => _all[id]?[1] == -1;

  static void save(String id, Duration pos, Duration total) {
    final all = _all;
    all[id] = [pos.inSeconds, total.inSeconds];
    _write(all);
  }

  static void markPlayed(String id) {
    final all = _all;
    all[id] = [0, -1];
    _write(all);
  }
}
