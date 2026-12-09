// Playback engine: live radio stations, podcast episodes and tracks from your folders.
// On Android, playback continues in the background with the notification and the lock screen.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart' show MediaItem;

import 'chapters.dart';
import 'equalizer.dart';
import 'history.dart';
import 'l10n/l10n.dart';
import 'models.dart';
import 'nextcloud.dart';
import 'offline.dart';
import 'stores.dart';

enum MediaKind { radio, episode, track }

class Media {
  Media({required this.id, required this.kind, required this.title, required this.subtitle, required this.url, this.artwork, this.station, this.notes,
      this.chapters, this.chaptersUrl, this.duration});

  factory Media.radio(Station s) =>
      Media(id: s.url, kind: MediaKind.radio, title: s.cleanTitle, subtitle: s.style.isNotEmpty ? s.style : (s.group == 'Radios' ? tr.liveRadio : trData(s.group)), url: s.url, artwork: s.hasLogo ? s.image : null, station: s);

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

  /// An episode or an album track, kept between launches (the chapters are loaded again from their link).
  Map<String, Object?> toJson() => {
        'id': id, 'kind': kind.name, 'title': title, 'subtitle': subtitle, 'url': url, 'artwork': artwork, 'notes': notes,
        'chaptersUrl': chaptersUrl, 'duration': duration?.inSeconds,
      };

  static Media? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], title = j['title'], url = j['url'];
    if (id is! String || title is! String || url is! String) return null;
    final seconds = j['duration'];
    // Saved before 1.12: always an episode. A radio station is never restored this way.
    final kind = j['kind'] == MediaKind.track.name ? MediaKind.track : MediaKind.episode;
    return Media(id: id, kind: kind, title: title, subtitle: j['subtitle'] as String? ?? '', url: url,
        artwork: j['artwork'] as String?, notes: j['notes'] as String?, chaptersUrl: j['chaptersUrl'] as String?,
        duration: seconds is int && seconds > 0 ? Duration(seconds: seconds) : null);
  }
}

/// Cover image: web URL or file on disk.
ImageProvider? imageFor(String? src) {
  if (src == null || src.isEmpty) return null;
  if (src.startsWith('http')) return NetworkImage(src, headers: nextcloud.headersFor(src));
  final path = src.startsWith('file://') ? Uri.parse(src).toFilePath() : src;
  final f = File(path);
  return f.existsSync() ? FileImage(f) : null;
}

final player = PlayerService();

/// On Android: voice boost (system amplifier). The equalizer is in equalizer.dart.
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
    _p.durationStream.listen((d) => duration.value = d ?? (current?.kind == MediaKind.episode ? duration.value : null));
    // Player closed or sent to the background: the episode's position is saved right away.
    _lifecycle = AppLifecycleListener(
      onHide: () => _saveProgress(true),
      onPause: () => _saveProgress(true),
      onDetach: () => _saveProgress(true),
    );
  }

  // ignore: unused_field
  late final AppLifecycleListener _lifecycle;

  final _p = AudioPlayer(
      audioPipeline: _enhancer == null ? null : AudioPipeline(androidAudioEffects: [_enhancer!, if (androidEqualizer != null) androidEqualizer!]));
  /// Current album played as a continuous list: tracks play back to back with no gap.
  bool _playlist = false;
  /// Chapters of the current episode.
  List<Chapter> chapters = [];
  bool get skipSilence => prefs.getBool('skip-silence') ?? false;
  bool get voiceBoost => prefs.getBool('voice-boost') ?? false;
  /// These two effects only exist on Android.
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
  /// Two colors taken from the artwork, for the full player's background.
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

  /// At launch: the episode or the album that was playing when Player was closed (paused, at its position),
  /// otherwise the last radio station.
  void restoreLastStation() {
    if (current == null && (_restoreLastEpisode() || _restoreLastAlbum())) return;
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

  /// Plays a list (album, episode) starting from item `start`.
  Future<void> playQueue(List<Media> items, [int start = 0]) async {
    if (start < 0 || start >= items.length) return;
    // Chosen by the user: starts from the beginning, not from a position restored at launch.
    _resumeAt = null;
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
    _resumeAt = null;
    // Album restored at launch, not started yet: played as one gapless list from that track.
    if (_p.processingState == ProcessingState.idle && queue.length > 1 && queue.every((m) => m.kind == MediaKind.track)) {
      queueIndex = index;
      return _startPlaylist(index);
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

  /// A whole album, loaded at once: gapless playback between tracks.
  Future<void> _startPlaylist(int start) async {
    _saveProgress(true);
    final token = ++_token;
    _playlist = true;
    isLoading = true;
    isPlaying = true;
    final resume = _takeResume(queue[start]);
    _setCurrent(queue[start]);
    try {
      await _p.setAudioSources([for (final m in queue) _source(m)], initialIndex: start, initialPosition: resume);
      if (token != _token) return;
      await _p.setSpeed(1);
      await _applyEffects(MediaKind.track);
      _finishing = false;
      _p.play();
    } catch (e) {
      if (token != _token) return;
      error = tr.notResponding(queue[start].title);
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

  // MARK: Last episode

  /// The episode being listened to is kept, so that Player reopens on it after being closed.
  static const _lastEpisodeKey = 'last-episode';

  void _rememberLast(Media m) {
    if (m.kind == MediaKind.episode) {
      prefs.setString(_lastEpisodeKey, jsonEncode(m.toJson()));
    } else {
      prefs.remove(_lastEpisodeKey);
    }
    _rememberAlbum(m);
  }

  /// Puts back the episode that was playing, paused at its saved position, ready to resume.
  /// Nothing is restored if it was played to the end.
  bool _restoreLastEpisode() {
    final raw = prefs.getString(_lastEpisodeKey);
    if (raw == null) return false;
    Media? m;
    try {
      m = Media.fromJson(jsonDecode(raw));
    } catch (_) {}
    if (m == null || EpisodeProgress.isPlayed(m.id)) return false;
    current = m;
    queue = [m];
    queueIndex = 0;
    coverUrl = m.artwork;
    final saved = EpisodeProgress.position(m.id) ?? Duration.zero;
    final left = EpisodeProgress.remaining(m.id);
    duration.value = m.duration ?? (left == null ? null : saved + left);
    position.value = saved;
    _updateTint();
    notifyListeners();
    return true;
  }

  // MARK: Last album

  /// The album (or track list) being listened to, with the current track and its position, so that
  /// Player reopens on it, paused, ready to resume. Local folders and Nextcloud only: a link that
  /// carries credentials in its query (Subsonic, Bandcamp) is never written to the settings.
  static const _lastAlbumKey = 'last-album';
  static const _lastAlbumPositionKey = 'last-album-position';
  /// Track restored at launch and the position to start it from, once.
  (String, Duration)? _resumeAt;

  static bool _storable(Media m) => m.kind == MediaKind.track && (m.isLocal || !Uri.parse(m.url).hasQuery);

  void _rememberAlbum(Media m, {int? index}) {
    final list = queue.isEmpty ? [m] : queue;
    if (m.kind != MediaKind.track || !list.every(_storable)) {
      prefs.remove(_lastAlbumKey);
      prefs.remove(_lastAlbumPositionKey);
      return;
    }
    var i = index ?? (queueIndex < list.length && list[queueIndex].id == m.id ? queueIndex : list.indexWhere((x) => x.id == m.id));
    if (i < 0) i = 0;
    prefs.setString(_lastAlbumKey, jsonEncode({'items': [for (final x in list) x.toJson()], 'index': i}));
    // The saved position is kept while it is the same track, until playback has really started:
    // if the track can't be played now (offline), the position is still there next time.
    try {
      final p = jsonDecode(prefs.getString(_lastAlbumPositionKey) ?? '{}');
      if (index == 0 || p is! Map || p['id'] != list[i].id) prefs.remove(_lastAlbumPositionKey);
    } catch (_) {
      prefs.remove(_lastAlbumPositionKey);
    }
  }

  void _saveAlbumPosition() {
    final c = current;
    if (c == null || c.kind != MediaKind.track || !prefs.containsKey(_lastAlbumKey)) return;
    prefs.setString(_lastAlbumPositionKey, jsonEncode({'id': c.id, 'seconds': position.value.inSeconds}));
  }

  bool _restoreLastAlbum() {
    final raw = prefs.getString(_lastAlbumKey);
    if (raw == null) return false;
    try {
      final j = jsonDecode(raw) as Map;
      final saved = j['items'] as List;
      final items = saved.map(Media.fromJson).whereType<Media>().where(_storable).toList();
      final index = j['index'];
      // Anything unreadable: nothing is restored, rather than the wrong track.
      if (items.isEmpty || items.length != saved.length || index is! int || index < 0 || index >= items.length) return false;
      final m = items[index];
      var at = Duration.zero;
      final p = jsonDecode(prefs.getString(_lastAlbumPositionKey) ?? '{}');
      if (p is Map && p['id'] == m.id && p['seconds'] is int && (p['seconds'] as int) >= 5) at = Duration(seconds: p['seconds'] as int);
      queue = items;
      queueIndex = index;
      current = m;
      coverUrl = m.artwork;
      _resumeAt = (m.id, at);
      duration.value = m.duration;
      position.value = at;
      _updateTint();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Position at which to start this track: the one saved when Player was closed, once.
  Duration? _takeResume(Media m) {
    final r = _resumeAt;
    _resumeAt = null;
    if (r == null || r.$1 != m.id || r.$2.inSeconds < 5) return null;
    return r.$2;
  }

  void _setCurrent(Media m) {
    current = m;
    _rememberLast(m);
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

  /// Shorten silences and voice boost: for episodes, on Android.
  /// Android's equalizer, however, can only be set once the audio is loaded: we apply it again here.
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
    final resume = _takeResume(m);
    _setCurrent(m);
    // Started right away: with mpv, loading a dead stream may never return.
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
      } else if (resume != null) {
        await _p.seek(resume);
      }
      _finishing = false;
      _p.play();
      if (m.station != null) _startLiveInfo(m.station!, token);
    } catch (e) {
      if (token != _token) return;
      // Many radio stations have moved to https: we try once more before giving up.
      if (m.kind == MediaKind.radio && url.startsWith('http://')) {
        return _start(m, link: 'https://${url.substring(7)}');
      }
      error = tr.notResponding(m.title);
      isPlaying = false;
      isLoading = false;
      notifyListeners();
    }
  }

  /// On Linux and Windows (mpv), an unreachable stream does not send an error: after 15 seconds
  /// without sound while playback was requested, we say so, so the user can retry.
  int _userStops = 0;

  void _watch(int token, Media m) {
    final stops = _userStops;
    Future.delayed(const Duration(seconds: 15), () {
      if (_token - token > 1 || error != null || stops != _userStops || current?.id != m.id) return;
      // The audio is progressing: all is well, whatever the reported state.
      if (_p.position > const Duration(seconds: 1)) return;
      if (_p.playing && _p.processingState == ProcessingState.ready) return;
      error = tr.notResponding(m.title);
      isPlaying = false;
      isLoading = false;
      _p.stop();
      notifyListeners();
    });
  }

  /// Turns a .pls / .m3u link into a direct stream link.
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
      // Played to the end: next time, the album starts again from its first track.
      if (c.kind == MediaKind.track && queue.isNotEmpty) _rememberAlbum(queue.first, index: 0);
    }
  }

  // MARK: Controls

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
      } else if (queue.length > 1 && queue.every((m) => m.kind == MediaKind.track) && queueIndex < queue.length) {
        // Album restored at launch: played as a whole again, from the saved track and position.
        await _startPlaylist(queueIndex);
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

  /// A live radio does not pause: we stop it, and resume at the live point.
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
    // Episode restored at launch and not started yet: the new position is kept for when it starts.
    if (_p.processingState == ProcessingState.idle && current?.kind == MediaKind.episode) {
      position.value = to < Duration.zero ? Duration.zero : to;
      _saveProgress(true);
      return;
    }
    // Album track restored at launch and not started yet: same, the position is kept for when it starts.
    final c = current;
    if (_p.processingState == ProcessingState.idle && c != null && c.kind == MediaKind.track && _resumeAt != null) {
      position.value = to < Duration.zero ? Duration.zero : to;
      _resumeAt = (c.id, position.value);
      _saveAlbumPosition();
      return;
    }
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
    if (c == null || position.value.inSeconds <= 0) return;
    if (c.kind == MediaKind.track) {
      // Not before the restored track has started: its saved position would be lost.
      if (_resumeAt != null) return;
      if (!force && DateTime.now().difference(_lastSave).inSeconds < 10) return;
      _lastSave = DateTime.now();
      _saveAlbumPosition();
      return;
    }
    final total = duration.value;
    if (c.kind != MediaKind.episode || total == null) return;
    if (!force && DateTime.now().difference(_lastSave).inSeconds < 10) return;
    _lastSave = DateTime.now();
    EpisodeProgress.save(c.id, position.value, total);
  }

  // MARK: Timer

  /// Stops playback at the end of the current episode or track.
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
        // Fade over the last 30 seconds.
        await _p.setVolume(volume * left / 30);
      }
    });
  }

  /// Raises the volume gently (alarm).
  Future<void> rampVolume(Duration over) async {
    const steps = 45;
    for (var i = 1; i <= steps; i++) {
      await _p.setVolume(volume * (0.05 + 0.95 * i / steps));
      await Future<void>.delayed(over ~/ steps);
    }
  }

  // MARK: Artwork colors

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

  // MARK: Current title

  void _icy(String? raw) {
    final s = current?.station;
    if (s == null || raw == null || RadioFrance.id(s.url) != null) return;
    final text = raw.trim();
    var artist = '', title = '';
    final m = RegExp(r'text="([^"]*)"').firstMatch(text);
    if (m != null) {
      // iHeart format: "Artist - text="Title" song_spot="M" …"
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
