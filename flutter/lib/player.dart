// Moteur de lecture : radios en direct et épisodes de podcasts.
// Sur Android, la lecture continue en arrière-plan avec la notification et l'écran verrouillé.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart' show MediaItem;

import 'models.dart';
import 'stores.dart';

enum MediaKind { radio, episode }

class Media {
  Media({required this.id, required this.kind, required this.title, required this.subtitle, required this.url, this.artwork, this.station});

  factory Media.radio(Station s) =>
      Media(id: s.url, kind: MediaKind.radio, title: s.cleanTitle, subtitle: s.subtitle, url: s.url, artwork: s.hasLogo ? s.image : null, station: s);

  factory Media.episode(Episode e) =>
      Media(id: e.audioUrl, kind: MediaKind.episode, title: e.title, subtitle: e.podcastTitle, url: e.audioUrl, artwork: e.artwork);

  final String id, title, subtitle, url;
  final MediaKind kind;
  final String? artwork;
  final Station? station;
}

final player = PlayerService();

class PlayerService extends ChangeNotifier {
  PlayerService() {
    _p.playerStateStream.listen((s) {
      final loading = s.processingState == ProcessingState.loading || s.processingState == ProcessingState.buffering;
      final playing = s.playing && s.processingState != ProcessingState.completed && s.processingState != ProcessingState.idle;
      if (s.processingState == ProcessingState.completed && current?.kind == MediaKind.episode) {
        EpisodeProgress.markPlayed(current!.id);
        _p.pause();
      }
      if (loading != isLoading || playing != isPlaying) {
        isLoading = loading;
        isPlaying = playing;
        notifyListeners();
      }
    });
    _p.icyMetadataStream.listen((m) => _icy(m?.info?.title));
    _p.positionStream.listen((pos) {
      position.value = pos;
      _saveProgress(false);
    });
    _p.durationStream.listen((d) => duration.value = d);
  }

  final _p = AudioPlayer();
  Media? current;
  bool isPlaying = false;
  bool isLoading = false;
  TrackInfo? track;
  String? program;
  String? coverUrl;
  String? error;
  DateTime? sleepAt;
  final position = ValueNotifier<Duration>(Duration.zero);
  final duration = ValueNotifier<Duration?>(null);

  Timer? _liveTimer;
  Timer? _sleepTimer;
  int _token = 0;
  DateTime _lastSave = DateTime(1970);

  bool get isLive => current?.kind == MediaKind.radio;

  void restoreLastStation() {
    final url = prefs.getString('last');
    final s = stations.list.where((x) => x.url == url).firstOrNull;
    if (current == null && s != null) {
      current = Media.radio(s);
      notifyListeners();
    }
  }

  Future<void> playStation(Station s) async {
    prefs.setString('last', s.url);
    await _start(Media.radio(s));
  }

  Future<void> playEpisode(Episode e) => _start(Media.episode(e));

  Future<void> _start(Media m, {String? link}) async {
    _saveProgress(true);
    final token = ++_token;
    current = m;
    track = null;
    program = null;
    error = null;
    coverUrl = m.artwork;
    isLoading = true;
    isPlaying = true;
    _liveTimer?.cancel();
    position.value = Duration.zero;
    duration.value = null;
    notifyListeners();
    final url = link ?? m.url;
    try {
      final source = AudioSource.uri(
        Uri.parse(await _resolve(url, m.kind)),
        tag: MediaItem(
          id: m.id,
          title: m.title,
          album: m.subtitle,
          artist: m.kind == MediaKind.radio ? m.subtitle : m.subtitle,
          artUri: m.artwork == null ? null : Uri.tryParse(m.artwork!),
        ),
      );
      await _p.setAudioSource(source);
      if (token != _token) return;
      if (m.kind == MediaKind.episode) {
        final saved = EpisodeProgress.position(m.id);
        if (saved != null && saved.inSeconds > 30) await _p.seek(saved);
      }
      _p.play();
      if (m.station != null) _startLiveInfo(m.station!, token);
    } catch (e) {
      if (token != _token) return;
      // Beaucoup de radios sont passées en https : on retente une fois avant d'abandonner.
      if (m.kind == MediaKind.radio && url.startsWith('http://')) {
        return _start(m, link: 'https://${url.substring(7)}');
      }
      error = '${m.title} ne répond pas pour le moment.';
      isPlaying = false;
      isLoading = false;
      notifyListeners();
    }
  }

  /// Transforme un lien .pls / .m3u en lien de flux direct.
  Future<String> _resolve(String link, MediaKind kind) async {
    if (kind != MediaKind.radio) return link;
    final lower = Uri.tryParse(link)?.path.toLowerCase() ?? '';
    if (!lower.endsWith('.pls') && !lower.endsWith('.m3u')) return link;
    final text = await Net.getText(link);
    if (text == null) return link;
    for (var line in text.split(RegExp(r'\r?\n'))) {
      line = line.trim();
      final eq = line.indexOf('=');
      if (line.toLowerCase().startsWith('file') && eq > 0) line = line.substring(eq + 1);
      if (line.startsWith('http')) return line;
    }
    return link;
  }

  // MARK: Commandes

  Future<void> toggle() async {
    if (isPlaying) {
      if (isLive) {
        await stop();
      } else {
        await pause();
      }
    } else if (current != null) {
      if (!isLive && _p.processingState != ProcessingState.idle) {
        _p.play();
      } else if (current!.station != null) {
        await playStation(current!.station!);
      } else {
        await _start(current!);
      }
    } else if (stations.list.isNotEmpty) {
      await playStation(stations.list.first);
    }
  }

  Future<void> pause() async {
    _saveProgress(true);
    await _p.pause();
  }

  /// Une radio en direct ne se met pas en pause : on coupe, et on reprend au direct.
  Future<void> stop() async {
    _saveProgress(true);
    _token++;
    _liveTimer?.cancel();
    await _p.stop();
    isPlaying = false;
    isLoading = false;
    notifyListeners();
  }

  Future<void> next() => _step(1);
  Future<void> previous() => _step(-1);

  Future<void> _step(int d) async {
    final list = stations.list;
    if (list.isEmpty) return;
    var i = list.indexWhere((s) => s.url == current?.station?.url);
    if (i < 0) i = d > 0 ? -1 : 0;
    await playStation(list[(i + d + list.length) % list.length]);
  }

  Future<void> seek(Duration to) async {
    if (isLive) return;
    await _p.seek(to < Duration.zero ? Duration.zero : to);
    _saveProgress(true);
  }

  Future<void> skip(int seconds) => seek(position.value + Duration(seconds: seconds));

  void _saveProgress(bool force) {
    final c = current;
    final total = duration.value;
    if (c == null || c.kind != MediaKind.episode || total == null || position.value.inSeconds <= 0) return;
    if (!force && DateTime.now().difference(_lastSave).inSeconds < 10) return;
    _lastSave = DateTime.now();
    EpisodeProgress.save(c.id, position.value, total);
  }

  // MARK: Arrêt programmé

  void sleepAfter(int? minutes) {
    _sleepTimer?.cancel();
    _p.setVolume(1);
    if (minutes == null) {
      sleepAt = null;
      notifyListeners();
      return;
    }
    sleepAt = DateTime.now().add(Duration(minutes: minutes));
    notifyListeners();
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) async {
      final left = sleepAt!.difference(DateTime.now()).inSeconds;
      if (left <= 0) {
        t.cancel();
        sleepAt = null;
        if (isLive) {
          await stop();
        } else {
          await pause();
        }
        await _p.setVolume(1);
        notifyListeners();
      } else if (left <= 30) {
        // Fondu sur les 30 dernières secondes.
        await _p.setVolume(left / 30);
      }
    });
  }

  // MARK: Titre en cours

  void _icy(String? raw) {
    final s = current?.station;
    if (s == null || raw == null || RadioFrance.id(s.url) != null) return;
    final text = raw.trim();
    var artist = '', title = '';
    final m = RegExp(r'text="([^"]*)"').firstMatch(text);
    if (m != null) {
      // Format iHeart : « Artiste - text="Titre" song_spot="M" … »
      title = m.group(1)!;
      artist = text.substring(0, m.start).trim();
      if (artist.endsWith('-')) artist = artist.substring(0, artist.length - 1);
    } else {
      final parts = text.split(' - ');
      if (parts.length >= 2) {
        artist = parts.first;
        title = parts.sublist(1).join(' - ');
      }
    }
    artist = artist.trim();
    title = title.trim();
    final name = s.cleanTitle.toLowerCase();
    if (artist.isEmpty || title.isEmpty || artist.toLowerCase() == name || title.toLowerCase() == name || title.contains('="')) {
      _setTrack(null);
    } else {
      _setTrack(TrackInfo(artist.unshout, title.unshout));
    }
  }

  Future<void> _setTrack(TrackInfo? t) async {
    if (t == track) return;
    track = t;
    coverUrl = current?.artwork;
    notifyListeners();
    if (t == null) return;
    final token = _token;
    final cover = t.coverUrl ?? await CoverFinder.cover(t.artist, t.title);
    if (token == _token && track == t && cover != null) {
      coverUrl = cover;
      notifyListeners();
    }
  }

  void _startLiveInfo(Station s, int token) {
    final id = RadioFrance.id(s.url);
    if (id == null) return;
    Future<void> poll() async {
      if (token != _token) return;
      final (t, prog, refresh) = await RadioFrance.now(id);
      if (token != _token) return;
      if (t == null) program = prog;
      await _setTrack(t);
      notifyListeners();
      _liveTimer = Timer(Duration(seconds: refresh), poll);
    }

    poll();
  }
}
