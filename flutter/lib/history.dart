// Journal des titres entendus à la radio, et artistes suivis :
// Player prévient quand l'un d'eux passe sur une de tes radios favorites de Radio France.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'l10n/l10n.dart';
import 'models.dart';
import 'notify.dart';
import 'player.dart';
import 'stores.dart';

class HeardTrack {
  HeardTrack({required this.artist, required this.title, required this.station, required this.stationUrl, required this.date, this.cover})
      : id = '${date.microsecondsSinceEpoch}';

  HeardTrack.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        artist = j['artist'] as String,
        title = j['title'] as String,
        station = j['station'] as String,
        stationUrl = j['stationUrl'] as String,
        date = DateTime.parse(j['date'] as String),
        cover = j['cover'] as String?;

  final String id, artist, title, station, stationUrl;
  final DateTime date;
  String? cover;

  TrackInfo get info => TrackInfo(artist, title, cover);

  Map<String, dynamic> toJson() =>
      {'id': id, 'artist': artist, 'title': title, 'station': station, 'stationUrl': stationUrl, 'date': date.toIso8601String(), 'cover': cover};
}

String normalize(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final lower = s.toLowerCase().trim();
  final b = StringBuffer();
  for (final ch in lower.split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

final history = History();

class History extends ChangeNotifier {
  List<HeardTrack> heard = [];
  List<String> followed = [];
  final Map<String, DateTime> _lastAlert = {};
  Timer? _watch;
  Timer? _saveTimer;

  File get _file => File('${dataFolder.path}${Platform.pathSeparator}.journal.json');

  void load() {
    followed = prefs.getStringList('followed-artists') ?? [];
    try {
      final list = jsonDecode(_file.readAsStringSync()) as List;
      heard = list.map((e) => HeardTrack.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {}
    startWatching();
  }

  void record(TrackInfo t, Station s) {
    if (heard.isNotEmpty && heard.first.artist == t.artist && heard.first.title == t.title && heard.first.stationUrl == s.url) {
      if (heard.first.cover == null && t.coverUrl != null) {
        heard.first.cover = t.coverUrl;
        _scheduleSave();
      }
      return;
    }
    heard.insert(0, HeardTrack(artist: t.artist, title: t.title, station: s.cleanTitle, stationUrl: s.url, date: DateTime.now(), cover: t.coverUrl));
    if (heard.length > 2000) heard = heard.sublist(0, 2000);
    _scheduleSave();
  }

  void attachCover(String cover, TrackInfo t) {
    for (final h in heard.take(3)) {
      if (h.artist == t.artist && h.title == t.title && h.cover == null) {
        h.cover = cover;
        _scheduleSave();
        return;
      }
    }
  }

  void remove(String id) {
    heard.removeWhere((h) => h.id == id);
    _scheduleSave();
  }

  void clear() {
    heard = [];
    _scheduleSave();
  }

  /// Le journal regroupé par jour.
  List<(DateTime, List<HeardTrack>)> days(String query) {
    final q = normalize(query);
    final list = q.isEmpty
        ? heard
        : heard.where((h) => normalize(h.artist).contains(q) || normalize(h.title).contains(q) || normalize(h.station).contains(q));
    final out = <(DateTime, List<HeardTrack>)>[];
    for (final h in list) {
      final d = DateTime(h.date.year, h.date.month, h.date.day);
      if (out.isNotEmpty && out.last.$1 == d) {
        out.last.$2.add(h);
      } else {
        out.add((d, [h]));
      }
    }
    return out;
  }

  void _scheduleSave() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      try {
        _file.writeAsStringSync(jsonEncode(heard.map((h) => h.toJson()).toList()));
      } catch (_) {}
    });
  }

  // Artistes suivis

  String? _followedKey(String artist) {
    final a = normalize(artist);
    for (final f in followed) {
      final n = normalize(f);
      if (a == n || a.startsWith('$n ') || a.contains(' $n') || a.contains('$n,')) return f;
    }
    return null;
  }

  bool isFollowed(String artist) => _followedKey(artist) != null;

  void toggleFollow(String artist) {
    final k = _followedKey(artist);
    if (k != null) {
      followed.remove(k);
    } else {
      followed.add(artist);
      followed.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      notifier.ask();
    }
    prefs.setStringList('followed-artists', followed);
    startWatching();
    notifyListeners();
  }

  void unfollow(String artist) {
    followed.remove(artist);
    prefs.setStringList('followed-artists', followed);
    notifyListeners();
  }

  /// Surveille le titre en cours des radios favorites de Radio France, tant que Player est ouvert.
  void startWatching() {
    _watch?.cancel();
    if (followed.isEmpty) return;
    Future<void> poll() async {
      final playing = player.isPlaying ? player.current?.station?.url : null;
      for (final s in stations.favoriteStations.where((s) => s.url != playing)) {
        final id = RadioFrance.id(s.url);
        if (id == null) continue;
        final (t, _, _) = await RadioFrance.now(id);
        if (t != null) notifyIfFollowed(t, s);
      }
    }

    poll();
    _watch = Timer.periodic(const Duration(seconds: 90), (_) => poll());
  }

  void notifyIfFollowed(TrackInfo t, Station s) {
    final k = _followedKey(t.artist);
    if (k == null) return;
    final key = '${normalize(k)}|${s.url}';
    final last = _lastAlert[key];
    if (last != null && DateTime.now().difference(last).inMinutes < 20) return;
    _lastAlert[key] = DateTime.now();
    notifier.show(tr.artistOnStation(t.artist, s.cleanTitle), tr.artistOnStationBody(t.title), payload: 'radio|${s.url}');
  }
}
