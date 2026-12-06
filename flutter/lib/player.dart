// Moteur de lecture : radios en direct, épisodes de podcasts et morceaux de tes dossiers.
// Sur Android, la lecture continue en arrière-plan avec la notification et l'écran verrouillé.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart' show MediaItem;

import 'chapters.dart';
import 'equalizer.dart';
import 'history.dart';
import 'models.dart';
import 'nextcloud.dart';
import 'offline.dart';
import 'stores.dart';

enum MediaKind { radio, episode, track }

class Media {
  Media({required this.id, required this.kind, required this.title, required this.subtitle, required this.url, this.artwork, this.station, this.notes,
      this.chapters, this.chaptersUrl, this.duration});

  factory Media.radio(Station s) =>
      Media(id: s.url, kind: MediaKind.radio, title: s.cleanTitle, subtitle: s.style.isNotEmpty ? s.style : (s.group == 'Radios' ? 'Radio en direct' : s.group), url: s.url, artwork: s.hasLogo ? s.image : null, station: s);

  factory Media.episode(Episode e) => Media(
      id: e.audioUrl, kind: MediaKind.episode, title: e.title, subtitle: e.podcastTitle, url: e.audioUrl, artwork: e.artwork, notes: e.summary,
      chapters: e.chapters, chaptersUrl: e.chaptersUrl, duration: e.duration);

  final String id, title, subtitle, url;
  final MediaKind kind;
  final String? artwork;
  final Station? station;
  final String? notes;
  final List<Chapter>? chapters;
  final String? chaptersUrl;
  final Duration? duration;

  bool get isLocal => !url.startsWith('http');
}

/// Image d'une pochette : adresse web ou fichier du disque.
ImageProvider? imageFor(String? src) {
  if (src == null || src.isEmpty) return null;
  if (src.startsWith('http')) return NetworkImage(src, headers: nextcloud.headersFor(src));
  final path = src.startsWith('file://') ? Uri.parse(src).toFilePath() : src;
  final f = File(path);
  return f.existsSync() ? FileImage(f) : null;
}

final player = PlayerService();

/// Sur Android : voix renforcée (amplificateur du système). L'égaliseur est dans equalizer.dart.
final _enhancer = Platform.isAndroid ? AndroidLoudnessEnhancer() : null;

class PlayerService extends ChangeNotifier {
  PlayerService() {
    _p.currentIndexStream.listen(_indexChanged);
    _p.playerStateStream.listen((s) {
      final loading = s.processingState == ProcessingState.loading || s.processingState == ProcessingState.buffering;
      final playing = s.playing && s.processingState != ProcessingState.completed && s.processingState != ProcessingState.idle;
      if (s.processingState == ProcessingState.completed) _finished();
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

  final _p = AudioPlayer(
      audioPipeline: _enhancer == null ? null : AudioPipeline(androidAudioEffects: [_enhancer!, if (androidEqualizer != null) androidEqualizer!]));
  /// Album en cours lu comme une liste continue : les morceaux s'enchaînent sans blanc.
  bool _playlist = false;
  /// Chapitres de l'épisode en cours.
  List<Chapter> chapters = [];
  bool get skipSilence => prefs.getBool('skip-silence') ?? false;
  bool get voiceBoost => prefs.getBool('voice-boost') ?? false;
  /// Ces deux effets n'existent que sur Android.
  bool get hasEffects => Platform.isAndroid;
  Media? current;
  List<Media> queue = [];
  int queueIndex = 0;
  bool isPlaying = false;
  bool isLoading = false;
  TrackInfo? track;
  String? program;
  String? coverUrl;
  String? error;
  DateTime? sleepAt;
  bool sleepAtEnd = false;
  double volume = 1;
  /// Deux couleurs tirées de la pochette, pour le fond du grand lecteur.
  (Color, Color)? tint;
  final position = ValueNotifier<Duration>(Duration.zero);
  final duration = ValueNotifier<Duration?>(null);

  Timer? _liveTimer;
  Timer? _sleepTimer;
  int _token = 0;
  DateTime _lastSave = DateTime(1970);
  String? _tintFor;
  bool _finishing = false;

  bool get isLive => current?.kind == MediaKind.radio;
  double get rate => prefs.getDouble('podcast-rate') ?? 1;

  void restoreLastStation() {
    final url = prefs.getString('last');
    final s = stations.list.where((x) => x.url == url).firstOrNull;
    if (current == null && s != null) {
      current = Media.radio(s);
      coverUrl = current!.artwork;
      _updateTint();
      notifyListeners();
    }
  }

  Future<void> playStation(Station s) async {
    prefs.setString('last', s.url);
    queue = [];
    queueIndex = 0;
    await _start(Media.radio(s));
  }

  Future<void> playEpisode(Episode e) => playQueue([Media.episode(e)]);

  /// Lit une liste (album, épisode) à partir de l'élément `start`.
  Future<void> playQueue(List<Media> items, [int start = 0]) async {
    if (start < 0 || start >= items.length) return;
    queue = items;
    queueIndex = start;
    if (items.length > 1 && items.every((m) => m.kind == MediaKind.track)) return _startPlaylist(start);
    await _start(items[start]);
  }

  Future<void> jump(int index) async {
    if (index < 0 || index >= queue.length) return;
    if (_playlist) {
      await _p.seek(Duration.zero, index: index);
      _p.play();
      return;
    }
    queueIndex = index;
    await _start(queue[index]);
  }

  AudioSource _source(Media m, {String? link}) {
    final art = m.artwork;
    final tag = MediaItem(
      id: m.id,
      title: m.title,
      album: m.subtitle,
      artist: m.subtitle,
      artUri: art == null ? null : (art.startsWith('http') ? Uri.tryParse(art) : Uri.file(art)),
    );
    final offline = downloads.localPath(m.id);
    if (offline != null) return AudioSource.file(offline, tag: tag);
    final url = link ?? m.url;
    if (m.isLocal) return AudioSource.file(url, tag: tag);
    return AudioSource.uri(Uri.parse(url), headers: nextcloud.headersFor(url), tag: tag);
  }

  /// Un album entier, chargé d'un coup : enchaînement sans blanc entre les morceaux.
  Future<void> _startPlaylist(int start) async {
    _saveProgress(true);
    final token = ++_token;
    _playlist = true;
    isLoading = true;
    isPlaying = true;
    _setCurrent(queue[start]);
    try {
      await _p.setAudioSources([for (final m in queue) _source(m)], initialIndex: start);
      if (token != _token) return;
      await _p.setSpeed(1);
      await _applyEffects(MediaKind.track);
      _finishing = false;
      _p.play();
    } catch (e) {
      if (token != _token) return;
      error = '${queue[start].title} ne répond pas pour le moment.';
      isPlaying = false;
      isLoading = false;
      notifyListeners();
    }
  }

  void _indexChanged(int? i) {
    if (!_playlist || i == null || i == queueIndex || i < 0 || i >= queue.length) return;
    queueIndex = i;
    if (sleepAtEnd) {
      sleepAtEnd = false;
      _p.pause();
      _p.seek(Duration.zero, index: i - 1 >= 0 ? i - 1 : 0);
    }
    _setCurrent(queue[i]);
  }

  void _setCurrent(Media m) {
    current = m;
    track = null;
    program = null;
    error = null;
    chapters = m.chapters ?? [];
    coverUrl = m.artwork;
    _updateTint();
    _liveTimer?.cancel();
    position.value = Duration.zero;
    duration.value = m.duration;
    notifyListeners();
  }

  /// Raccourcir les silences et voix renforcée : pour les épisodes, sur Android.
  /// L'égaliseur d'Android, lui, ne se règle qu'une fois le son chargé : on le reprend ici.
  Future<void> _applyEffects(MediaKind kind) async {
    if (!Platform.isAndroid) return;
    unawaited(equalizer.apply());
    final episode = kind == MediaKind.episode;
    try {
      await _p.setSkipSilenceEnabled(episode && skipSilence);
      await _enhancer?.setTargetGain(0.7);
      await _enhancer?.setEnabled(episode && voiceBoost);
    } catch (_) {}
  }

  Future<void> setSkipSilence(bool on) async {
    await prefs.setBool('skip-silence', on);
    await _applyEffects(current?.kind ?? MediaKind.radio);
    notifyListeners();
  }

  Future<void> setVoiceBoost(bool on) async {
    await prefs.setBool('voice-boost', on);
    await _applyEffects(current?.kind ?? MediaKind.radio);
    notifyListeners();
  }

  Future<void> _start(Media m, {String? link}) async {
    _saveProgress(true);
    final token = ++_token;
    _playlist = false;
    isLoading = true;
    isPlaying = true;
    _setCurrent(m);
    // Lancé dès maintenant : avec mpv, le chargement d'un flux mort peut ne jamais rendre la main.
    if (link == null) _watch(token, m);
    final url = link ?? m.url;
    try {
      final resolved = m.isLocal ? url : await _resolve(url, m.kind);
      await _p.setAudioSource(_source(m, link: resolved));
      if (token != _token) return;
      await _p.setSpeed(m.kind == MediaKind.episode ? rate : 1);
      await _applyEffects(m.kind);
      if (m.kind == MediaKind.episode && chapters.isEmpty) {
        Chapters.load(m).then((list) {
          if (token == _token) {
            chapters = list;
            notifyListeners();
          }
        });
      }
      if (m.kind == MediaKind.episode) {
        final saved = EpisodeProgress.position(m.id);
        if (saved != null && saved.inSeconds > 30) await _p.seek(saved);
      }
      _finishing = false;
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

  /// Sous Linux et Windows (mpv), un flux injoignable n'envoie pas d'erreur : au bout de 15 secondes
  /// sans son alors qu'on a demandé la lecture, on le dit, pour pouvoir réessayer.
  int _userStops = 0;

  void _watch(int token, Media m) {
    final stops = _userStops;
    Future.delayed(const Duration(seconds: 15), () {
      if (_token - token > 1 || error != null || stops != _userStops || current?.id != m.id) return;
      // Le son avance : tout va bien, quel que soit l'état annoncé.
      if (_p.position > const Duration(seconds: 1)) return;
      if (_p.playing && _p.processingState == ProcessingState.ready) return;
      error = '${m.title} ne répond pas pour le moment.';
      isPlaying = false;
      isLoading = false;
      _p.stop();
      notifyListeners();
    });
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

  void _finished() {
    final c = current;
    if (c == null || c.kind == MediaKind.radio || _finishing) return;
    _finishing = true;
    if (_playlist) {
      _p.pause();
      _p.seek(Duration.zero, index: 0);
      return;
    }
    if (c.kind == MediaKind.episode) EpisodeProgress.markPlayed(c.id);
    if (sleepAtEnd) {
      sleepAtEnd = false;
      _p.pause();
      notifyListeners();
      return;
    }
    if (queueIndex + 1 < queue.length) {
      jump(queueIndex + 1);
    } else {
      _p.pause();
      _p.seek(Duration.zero);
    }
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
    _userStops++;
    _saveProgress(true);
    await _p.pause();
  }

  /// Une radio en direct ne se met pas en pause : on coupe, et on reprend au direct.
  Future<void> stop() async {
    _userStops++;
    _saveProgress(true);
    _token++;
    _liveTimer?.cancel();
    await _p.stop();
    isPlaying = false;
    isLoading = false;
    notifyListeners();
  }

  Future<void> next() async {
    if (_playlist) {
      if (_p.hasNext) await _p.seekToNext();
      return;
    }
    if (!isLive && queueIndex + 1 < queue.length) return jump(queueIndex + 1);
    if (isLive || queue.isEmpty) return _step(1);
  }

  Future<void> previous() async {
    if (_playlist) {
      if (position.value.inSeconds > 5 || !_p.hasPrevious) return seek(Duration.zero);
      return _p.seekToPrevious();
    }
    if (!isLive && queue.isNotEmpty) {
      if (position.value.inSeconds > 5 || queueIndex == 0) return seek(Duration.zero);
      return jump(queueIndex - 1);
    }
    return _step(-1);
  }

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

  Future<void> setRate(double r) async {
    await prefs.setDouble('podcast-rate', r);
    if (current?.kind == MediaKind.episode) await _p.setSpeed(r);
    notifyListeners();
  }

  Future<void> setVolume(double v) async {
    volume = v;
    await _p.setVolume(v);
    notifyListeners();
  }

  void _saveProgress(bool force) {
    final c = current;
    final total = duration.value;
    if (c == null || c.kind != MediaKind.episode || total == null || position.value.inSeconds <= 0) return;
    if (!force && DateTime.now().difference(_lastSave).inSeconds < 10) return;
    _lastSave = DateTime.now();
    EpisodeProgress.save(c.id, position.value, total);
  }

  // MARK: Minuteur

  /// Arrête la lecture à la fin de l'épisode ou du morceau en cours.
  void sleepAtEndOfItem() {
    _sleepTimer?.cancel();
    sleepAt = null;
    sleepAtEnd = true;
    notifyListeners();
  }

  void sleepAfter(int? minutes) {
    _sleepTimer?.cancel();
    sleepAtEnd = false;
    _p.setVolume(volume);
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
        await _p.setVolume(volume);
        notifyListeners();
      } else if (left <= 30) {
        // Fondu sur les 30 dernières secondes.
        await _p.setVolume(volume * left / 30);
      }
    });
  }

  /// Monte le volume doucement (réveil).
  Future<void> rampVolume(Duration over) async {
    const steps = 45;
    for (var i = 1; i <= steps; i++) {
      await _p.setVolume(volume * (0.05 + 0.95 * i / steps));
      await Future<void>.delayed(over ~/ steps);
    }
  }

  // MARK: Couleurs de la pochette

  Future<void> _updateTint() async {
    final src = coverUrl;
    if (src == _tintFor) return;
    _tintFor = src;
    final provider = imageFor(src);
    if (provider == null) {
      tint = null;
      notifyListeners();
      return;
    }
    try {
      final scheme = await ColorScheme.fromImageProvider(provider: provider, brightness: Brightness.dark);
      if (_tintFor != src) return;
      final top = Color.lerp(scheme.primaryContainer, Colors.black, 0.25)!;
      final bottom = Color.lerp(scheme.primaryContainer, Colors.black, 0.6)!;
      tint = (top, bottom);
      notifyListeners();
    } catch (_) {}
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
    final st = current?.station;
    if (t != null && st != null) history.record(t, st);
    coverUrl = current?.artwork;
    _updateTint();
    notifyListeners();
    if (t == null) return;
    final token = _token;
    final cover = t.coverUrl ?? await CoverFinder.cover(t.artist, t.title);
    if (token == _token && track == t && cover != null) {
      history.attachCover(cover, t);
      coverUrl = cover;
      _updateTint();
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
