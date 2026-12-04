// Temps d'écoute, rangé par jour. Tout reste sur l'appareil : Player n'envoie rien.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'history.dart';
import 'player.dart';
import 'stores.dart';

class ListenEntry {
  ListenEntry(this.day, this.kind, this.name, this.artist, this.artwork, this.seconds);

  ListenEntry.fromJson(Map<String, dynamic> j)
      : day = DateTime.parse(j['day'] as String),
        kind = MediaKind.values.byName(j['kind'] as String),
        name = j['name'] as String,
        artist = j['artist'] as String? ?? '',
        artwork = j['artwork'] as String?,
        seconds = (j['seconds'] as num).toDouble();

  final DateTime day;
  final MediaKind kind;
  final String name, artist;
  String? artwork;
  double seconds;

  Map<String, dynamic> toJson() =>
      {'day': day.toIso8601String(), 'kind': kind.name, 'name': name, 'artist': artist, 'artwork': artwork, 'seconds': seconds};
}

enum Period { week, month, year }

extension PeriodInfo on Period {
  String get label => switch (this) { Period.week => '7 jours', Period.month => 'Ce mois', Period.year => 'Cette année' };

  DateTime get start {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (this) {
      Period.week => today.subtract(const Duration(days: 6)),
      Period.month => DateTime(now.year, now.month),
      Period.year => DateTime(now.year),
    };
  }
}

class Rank {
  Rank(this.name, this.detail, this.artwork, this.seconds);
  final String name, detail;
  String? artwork;
  double seconds;
}

class Bucket {
  Bucket(this.label, this.hours);
  final String label;
  final Map<MediaKind, double> hours;
  double get total => hours.values.fold(0, (a, b) => a + b);
}

final listening = ListeningStats();

class ListeningStats extends ChangeNotifier {
  final Map<String, ListenEntry> _entries = {};
  bool _dirty = false;
  DateTime _lastSave = DateTime.now();

  File get _file => File('${dataFolder.path}${Platform.pathSeparator}.ecoute.json');

  void load() {
    try {
      final m = jsonDecode(_file.readAsStringSync()) as Map;
      m.forEach((k, v) => _entries[k as String] = ListenEntry.fromJson(Map<String, dynamic>.from(v as Map)));
    } catch (_) {}
    // Toutes les 15 secondes, on compte l'écoute en cours.
    Timer.periodic(const Duration(seconds: 15), (_) {
      final c = player.current;
      if (c != null && player.isPlaying && !player.isLoading && player.error == null) add(15, c);
    });
  }

  void add(double seconds, Media item) {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    var name = item.title, artist = '';
    String? art = item.artwork;
    switch (item.kind) {
      case MediaKind.radio:
        artist = player.track?.artist ?? '';
      case MediaKind.track:
        final parts = item.subtitle.split(' · ');
        artist = parts.length > 1 ? parts.first : '';
        name = parts.length > 1 ? parts.sublist(1).join(' · ') : item.subtitle;
      case MediaKind.episode:
        name = item.subtitle;
    }
    final key = '${day.millisecondsSinceEpoch}|${item.kind.name}|$name|$artist';
    final e = _entries.putIfAbsent(key, () => ListenEntry(day, item.kind, name, artist, art, 0));
    e.seconds += seconds;
    e.artwork ??= art;
    _dirty = true;
    if (DateTime.now().difference(_lastSave).inSeconds > 60) save();
    notifyListeners();
  }

  void save() {
    if (!_dirty) return;
    _dirty = false;
    _lastSave = DateTime.now();
    try {
      _file.writeAsStringSync(jsonEncode(_entries.map((k, v) => MapEntry(k, v.toJson()))));
    } catch (_) {}
  }

  void reset() {
    _entries.clear();
    _dirty = true;
    save();
    notifyListeners();
  }

  Iterable<ListenEntry> list(Period p) => _entries.values.where((e) => !e.day.isBefore(p.start));

  double total(Period p, [MediaKind? kind]) =>
      list(p).where((e) => kind == null || e.kind == kind).fold(0, (a, e) => a + e.seconds);

  int activeDays(Period p) => list(p).map((e) => e.day).toSet().length;

  List<Rank> top(MediaKind kind, Period p, {int limit = 5}) {
    final out = <String, Rank>{};
    for (final e in list(p).where((e) => e.kind == kind)) {
      final detail = kind == MediaKind.track ? e.artist : '';
      final r = out.putIfAbsent('${e.name}|$detail', () => Rank(e.name, detail, e.artwork, 0));
      r.seconds += e.seconds;
      r.artwork ??= e.artwork;
    }
    final l = out.values.toList()..sort((a, b) => b.seconds.compareTo(a.seconds));
    return l.take(limit).toList();
  }

  /// Temps passé sur un album, depuis toujours.
  double listened(String album, String artist) => _entries.values
      .where((e) => e.kind == MediaKind.track && e.name == album && (artist.isEmpty || e.artist == artist))
      .fold(0, (a, e) => a + e.seconds);

  List<Rank> topArtists(Period p, {int limit = 5}) {
    final out = <String, Rank>{};
    for (final e in list(p).where((e) => e.artist.isNotEmpty && e.kind != MediaKind.episode)) {
      final r = out.putIfAbsent(normalize(e.artist), () => Rank(e.artist, '', null, 0));
      r.seconds += e.seconds;
      if (e.kind == MediaKind.track) r.artwork ??= e.artwork;
    }
    final l = out.values.toList()..sort((a, b) => b.seconds.compareTo(a.seconds));
    return l.take(limit).toList();
  }

  static const _days = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
  static const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

  /// Heures d'écoute par jour (7 jours), par semaine (mois) ou par mois (année).
  List<Bucket> buckets(Period p) {
    final starts = <DateTime>[];
    final labels = <String>[];
    final now = DateTime.now();
    switch (p) {
      case Period.week:
        for (var i = 0; i < 7; i++) {
          final d = p.start.add(Duration(days: i));
          starts.add(d);
          labels.add(_days[d.weekday - 1]);
        }
      case Period.month:
        final next = DateTime(now.year, now.month + 1);
        var d = p.start.subtract(Duration(days: p.start.weekday - 1));
        while (d.isBefore(next)) {
          starts.add(d);
          labels.add('${d.isBefore(p.start) ? 1 : d.day}');
          d = d.add(const Duration(days: 7));
        }
      case Period.year:
        for (var m = 1; m <= 12; m++) {
          starts.add(DateTime(now.year, m));
          labels.add(_months[m - 1]);
        }
    }
    final entries = list(p).toList();
    final out = <Bucket>[];
    for (var i = 0; i < starts.length; i++) {
      final s = starts[i];
      final e = i + 1 < starts.length ? starts[i + 1] : (p == Period.year ? DateTime(now.year + 1) : s.add(const Duration(days: 7)));
      final hours = <MediaKind, double>{};
      for (final k in MediaKind.values) {
        hours[k] = entries.where((x) => x.kind == k && !x.day.isBefore(s) && x.day.isBefore(e)).fold<double>(0, (a, x) => a + x.seconds) / 3600;
      }
      out.add(Bucket(labels[i], hours));
    }
    return out;
  }

  static String hours(double seconds) {
    final m = seconds ~/ 60;
    if (m < 60) return '$m min';
    final h = m / 60;
    return h < 10 ? '${h.toStringAsFixed(1).replaceAll('.', ',')} h' : '${h.round()} h';
  }
}
