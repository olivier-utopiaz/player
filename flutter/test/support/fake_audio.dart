// In-memory replacement for the native audio engine used by just_audio (ExoPlayer, mpv…).
// The real PlayerService code runs unchanged; only the bottom layer is swapped, so the tests
// can check what Player asks the engine to do (which source, which position) without playing sound.

import 'dart:async';

import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

class FakeAudioPlatform extends JustAudioPlatform {
  final players = <FakeAudioPlayer>[];

  /// The most recently created player (PlayerService owns exactly one).
  FakeAudioPlayer get last => players.last;

  /// Installs this fake as the engine of every AudioPlayer created afterwards.
  static FakeAudioPlatform install() {
    final fake = FakeAudioPlatform();
    JustAudioPlatform.instance = fake;
    return fake;
  }

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    final p = FakeAudioPlayer(request.id);
    players.add(p);
    return p;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest request) async => DisposePlayerResponse();

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(DisposeAllPlayersRequest request) async => DisposeAllPlayersResponse();
}

class FakeAudioPlayer extends AudioPlayerPlatform {
  FakeAudioPlayer(super.id);

  /// Duration reported for every loaded source.
  static Duration sourceDuration = const Duration(minutes: 60);

  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();

  /// URIs of the sources of each load, in order (an album is one load with several URIs).
  final loads = <List<String>>[];
  /// Index requested by each load (the track an album starts from).
  final loadIndexes = <int?>[];
  /// Positions requested by seek(), in order.
  final seeks = <Duration?>[];
  bool playing = false;
  double? speed;

  Duration _position = Duration.zero;
  int? _index;
  ProcessingStateMessage _state = ProcessingStateMessage.idle;

  void _emit() => _events.add(PlaybackEventMessage(
        processingState: _state,
        updateTime: DateTime.now(),
        updatePosition: _position,
        bufferedPosition: _position,
        duration: sourceDuration,
        icyMetadata: null,
        currentIndex: _index,
        androidAudioSessionId: null,
      ));

  /// Simulates the end of the current item, as the engine reports it. The position is left as it is
  /// on purpose: a position near the end would already mark an episode as played on its own
  /// (EpisodeProgress.save), and the tests could not tell whether the end of playback did it.
  void complete() {
    _state = ProcessingStateMessage.completed;
    _emit();
  }

  static List<String> _uris(AudioSourceMessage m) => switch (m) {
        UriAudioSourceMessage u => [u.uri],
        ConcatenatingAudioSourceMessage c => [for (final child in c.children) ..._uris(child)],
        ClippingAudioSourceMessage c => _uris(c.child),
        LoopingAudioSourceMessage l => _uris(l.child),
        _ => <String>[],
      };

  /// Simulates pause or play pressed outside the app (notification, lock screen, headset).
  void pressOutside({required bool play}) {
    playing = play;
    _data.add(PlayerDataMessage(playing: play));
  }

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    loads.add(_uris(request.audioSourceMessage));
    loadIndexes.add(request.initialIndex);
    _index = request.initialIndex ?? 0;
    _position = request.initialPosition ?? Duration.zero;
    _state = ProcessingStateMessage.ready;
    _emit();
    return LoadResponse(duration: sourceDuration);
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    playing = true;
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    playing = false;
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    seeks.add(request.position);
    _position = request.position ?? Duration.zero;
    if (request.index != null) _index = request.index;
    if (_state == ProcessingStateMessage.completed) _state = ProcessingStateMessage.ready;
    _emit();
    return SeekResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async {
    speed = request.speed;
    return SetSpeedResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async => SetVolumeResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async => SetPitchResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(SetSkipSilenceRequest request) async => SetSkipSilenceResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async => SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(SetShuffleModeRequest request) async => SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(SetShuffleOrderRequest request) async => SetShuffleOrderResponse();
  @override
  Future<SetAutomaticallyWaitsToMinimizeStallingResponse> setAutomaticallyWaitsToMinimizeStalling(
          SetAutomaticallyWaitsToMinimizeStallingRequest request) async =>
      SetAutomaticallyWaitsToMinimizeStallingResponse();
  @override
  Future<SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse> setCanUseNetworkResourcesForLiveStreamingWhilePaused(
          SetCanUseNetworkResourcesForLiveStreamingWhilePausedRequest request) async =>
      SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse();
  @override
  Future<SetPreferredPeakBitRateResponse> setPreferredPeakBitRate(SetPreferredPeakBitRateRequest request) async =>
      SetPreferredPeakBitRateResponse();
  @override
  Future<SetAllowsExternalPlaybackResponse> setAllowsExternalPlayback(SetAllowsExternalPlaybackRequest request) async =>
      SetAllowsExternalPlaybackResponse();
  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(SetAndroidAudioAttributesRequest request) async =>
      SetAndroidAudioAttributesResponse();
  @override
  Future<ConcatenatingInsertAllResponse> concatenatingInsertAll(ConcatenatingInsertAllRequest request) async =>
      ConcatenatingInsertAllResponse();
  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(ConcatenatingRemoveRangeRequest request) async =>
      ConcatenatingRemoveRangeResponse();
  @override
  Future<ConcatenatingMoveResponse> concatenatingMove(ConcatenatingMoveRequest request) async => ConcatenatingMoveResponse();

  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    await _events.close();
    await _data.close();
    return DisposeResponse();
  }
}
