// Sound quality of what is playing, as on Mac: format, bitrate, sample rate and bit depth.
// Linux and Windows: read from mpv while playing. Everywhere: radio stream headers (icy-br, content-type)
// and the header of local files (FLAC, WAV, MP3, M4A), so Android shows it too.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'mpv_audio.dart';
import 'nextcloud.dart';
import 'offline.dart';
import 'player.dart';

class AudioTech {
  AudioTech({this.codec = '', this.kbps = 0, this.sampleRate = 0, this.bits = 0});

  String codec;

  /// Bitrate in kbit/s (0 = unknown).
  int kbps;

  /// Hz (0 = unknown).
  int sampleRate;

  /// Bit depth of lossless files (0 = unknown or lossy).
  int bits;

  bool get isLossless => const ['FLAC', 'ALAC', 'WAV', 'AIFF', 'APE', 'WavPack'].contains(codec);
  bool get isHiRes => isLossless && (bits > 16 || sampleRate > 48000);
  bool get isEmpty => codec.isEmpty && kbps == 0 && sampleRate == 0;

  /// "FLAC · 24 bits/96 kHz" or "MP3 · 320 kbit/s · 44.1 kHz".
  String get label {
    final khz = sampleRate > 0 ? _khz(sampleRate) : '';
    final parts = <String>[if (codec.isNotEmpty) codec];
    if (isLossless && bits > 0 && khz.isNotEmpty) {
      parts.add('$bits bits/$khz kHz');
    } else {
      if (kbps > 0) parts.add('$kbps kbit/s');
      if (khz.isNotEmpty) parts.add('$khz kHz');
    }
    return parts.join(' · ');
  }

  static String _khz(int hz) {
    final v = hz / 1000;
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }

  /// Fills what is missing from another reading.
  void merge(AudioTech o) {
    if (codec.isEmpty) codec = o.codec;
    if (kbps == 0) kbps = o.kbps;
    if (sampleRate == 0) sampleRate = o.sampleRate;
    if (bits == 0) bits = o.bits;
  }
}

final audioQuality = AudioQuality();

/// Quality of the current media, updated when it changes.
class AudioQuality extends ChangeNotifier {
  AudioQuality() {
    player.addListener(_changed);
  }

  AudioTech? current;
  String? _for;
  int _token = 0;
  bool _reading = false;

  void _changed() {
    final c = player.current;
    if (c?.id == _for) {
      // mpv only knows the bitrate once the sound flows: read again when playback starts.
      if (!_reading && player.isPlaying && !player.isLoading && (current == null || current!.kbps == 0)) _inspect(c!, again: true);
      return;
    }
    _for = c?.id;
    current = null;
    notifyListeners();
    if (c != null) _inspect(c);
  }

  Future<void> _inspect(Media m, {bool again = false}) async {
    final token = again ? _token : ++_token;
    final t = current ?? AudioTech();
    if (!again) {
      final offline = downloads.localPath(m.id);
      final file = offline ?? (m.isLocal ? (m.url.startsWith('file://') ? Uri.parse(m.url).toFilePath() : m.url) : null);
      try {
        if (file != null) {
          t.merge(await fileTech(file, m.duration ?? player.duration.value));
        } else if (m.kind == MediaKind.radio) {
          t.merge(await streamTech(m.url));
        } else {
          t.merge(AudioTech(codec: codecForName(Uri.tryParse(m.url)?.path ?? '')));
        }
      } catch (_) {}
      if (token != _token) return;
      if (!t.isEmpty) {
        current = t;
        notifyListeners();
      }
    }
    if (!(Platform.isLinux || Platform.isWindows) || _reading) return;
    _reading = true;
    try {
      await _readMpv(m, token);
    } finally {
      _reading = false;
    }
  }

  Future<void> _readMpv(Media m, int token) async {
    // mpv: what is really decoded. Read a few times, the bitrate needs a few seconds of sound.
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (token != _token || player.current?.id != m.id) return;
      final p = await MpvAudio.properties(['audio-codec-name', 'audio-bitrate', 'audio-params/samplerate']);
      if (p.isEmpty) continue;
      final mpv = AudioTech(
        codec: _mpvCodec(p['audio-codec-name'] ?? ''),
        kbps: ((double.tryParse(p['audio-bitrate'] ?? '') ?? 0) / 1000).round(),
        sampleRate: int.tryParse(p['audio-params/samplerate'] ?? '') ?? 0,
      );
      final merged = current ?? AudioTech();
      // mpv knows best for the codec and sample rate; the file header for the bit depth.
      if (mpv.codec.isNotEmpty) merged.codec = mpv.codec;
      if (mpv.sampleRate > 0) merged.sampleRate = mpv.sampleRate;
      if (mpv.kbps > 0) merged.kbps = mpv.kbps;
      current = merged;
      notifyListeners();
      if (merged.kbps > 0) return;
    }
  }

  static String _mpvCodec(String name) => switch (name.toLowerCase()) {
        'mp3' || 'mp3float' => 'MP3',
        'aac' || 'aac_fixed' || 'aac_latm' => 'AAC',
        'flac' => 'FLAC',
        'alac' => 'ALAC',
        'opus' => 'Opus',
        'vorbis' => 'Vorbis',
        'ape' => 'APE',
        'wavpack' => 'WavPack',
        final n when n.startsWith('pcm') => 'WAV',
        final n => n.toUpperCase(),
      };

  // MARK: Radio streams

  /// Reads only the headers of the stream (icy-br, icy-sr, content-type), then hangs up.
  static Future<AudioTech> streamTech(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('Icy-MetaData', '1');
      nextcloud.headersFor(url)?.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 8));
      final type = res.headers.contentType?.mimeType ?? '';
      final br = res.headers.value('icy-br')?.split(',').first.trim();
      final sr = res.headers.value('icy-sr') ?? _icyAudioInfo(res.headers.value('ice-audio-info'), 'samplerate');
      unawaited(res.listen(null).cancel());
      return AudioTech(codec: codecForMime(type), kbps: int.tryParse(br ?? '') ?? 0, sampleRate: int.tryParse(sr ?? '') ?? 0);
    } catch (_) {
      return AudioTech();
    } finally {
      client.close(force: true);
    }
  }

  static String? _icyAudioInfo(String? info, String key) {
    if (info == null) return null;
    for (final part in info.split(';')) {
      final kv = part.split('=');
      if (kv.length == 2 && kv[0].trim().toLowerCase().endsWith(key)) return kv[1].trim();
    }
    return null;
  }

  static String codecForMime(String mime) => switch (mime.toLowerCase()) {
        'audio/mpeg' || 'audio/mp3' => 'MP3',
        'audio/aac' || 'audio/aacp' || 'audio/x-aac' || 'audio/mp4' => 'AAC',
        'audio/ogg' || 'application/ogg' => 'Ogg',
        'audio/opus' => 'Opus',
        'audio/flac' || 'audio/x-flac' => 'FLAC',
        'application/vnd.apple.mpegurl' || 'application/x-mpegurl' || 'audio/mpegurl' || 'audio/x-mpegurl' => 'HLS',
        _ => '',
      };

  static String codecForName(String name) {
    final ext = name.split('.').last.toLowerCase();
    return switch (ext) {
      'mp3' => 'MP3',
      'm4a' || 'aac' || 'mp4' => 'AAC',
      'flac' => 'FLAC',
      'wav' => 'WAV',
      'aif' || 'aiff' => 'AIFF',
      'ogg' || 'oga' => 'Vorbis',
      'opus' => 'Opus',
      'ape' => 'APE',
      'wv' => 'WavPack',
      _ => '',
    };
  }

  // MARK: Files

  /// Format, sample rate and bit depth read from the start of the file; bitrate from size and duration.
  static Future<AudioTech> fileTech(String path, Duration? duration) async {
    final f = File(path);
    final t = AudioTech(codec: codecForName(path));
    RandomAccessFile? raf;
    try {
      final size = await f.length();
      raf = await f.open();
      final head = await raf.read(64 * 1024);
      switch (t.codec) {
        case 'FLAC':
          _flac(head, t);
        case 'WAV':
          _wav(head, t);
        case 'MP3':
          _mp3(head, t);
        case 'AAC':
          // ALAC and AAC share the .m4a extension.
          if (_find(head, 'alac') >= 0) t.codec = 'ALAC';
      }
      if (t.kbps == 0 && duration != null && duration.inSeconds > 0) {
        t.kbps = (size * 8 / duration.inMilliseconds).round();
      }
      if (t.kbps == 0 && t.isLossless && t.sampleRate > 0 && t.bits > 0 && t.codec == 'WAV') {
        t.kbps = t.sampleRate * t.bits * 2 ~/ 1000;
      }
    } catch (_) {
      // Unreadable file: the format from its name is enough.
    } finally {
      await raf?.close();
    }
    return t;
  }

  static int _find(Uint8List data, String text) {
    final codes = text.codeUnits;
    outer:
    for (var i = 0; i + codes.length <= data.length; i++) {
      for (var j = 0; j < codes.length; j++) {
        if (data[i + j] != codes[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  /// STREAMINFO: 20 bits of sample rate, 3 bits of channels, 5 bits of bit depth.
  static void _flac(Uint8List d, AudioTech t) {
    final i = _find(d, 'fLaC');
    if (i < 0 || d.length < i + 8 + 18) return;
    final s = i + 8 + 10;
    t.sampleRate = (d[s] << 12) | (d[s + 1] << 4) | (d[s + 2] >> 4);
    t.bits = (((d[s + 3] & 0x01) << 4) | (d[s + 3] >> 4)) + 1;
  }

  static void _wav(Uint8List d, AudioTech t) {
    final i = _find(d, 'fmt ');
    if (i < 0 || d.length < i + 24) return;
    final b = ByteData.sublistView(d);
    t.sampleRate = b.getUint32(i + 12, Endian.little);
    t.bits = b.getUint16(i + 22, Endian.little);
  }

  /// First MPEG frame header after the ID3 tag: bitrate and sample rate (constant bitrate files).
  static void _mp3(Uint8List d, AudioTech t) {
    var i = 0;
    if (d.length > 10 && d[0] == 0x49 && d[1] == 0x44 && d[2] == 0x33) {
      i = 10 + ((d[6] & 0x7f) << 21 | (d[7] & 0x7f) << 14 | (d[8] & 0x7f) << 7 | (d[9] & 0x7f));
    }
    for (; i + 4 < d.length; i++) {
      if (d[i] != 0xFF || (d[i + 1] & 0xE0) != 0xE0) continue;
      final version = (d[i + 1] >> 3) & 3; // 3 = MPEG-1, 2 = MPEG-2, 0 = MPEG-2.5
      final layer = (d[i + 1] >> 1) & 3; // 1 = layer III
      final bi = d[i + 2] >> 4, si = (d[i + 2] >> 2) & 3;
      if (layer != 1 || bi == 0 || bi == 15 || si == 3 || version == 1) continue;
      const v1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
      const v2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
      const rates = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]};
      t.kbps = version == 3 ? v1[bi] : v2[bi];
      t.sampleRate = rates[version]![si];
      // Variable bitrate (Xing/Info header): the average from size and duration is better.
      if (_find(Uint8List.sublistView(d, i, (i + 200).clamp(0, d.length)), 'Xing') >= 0) t.kbps = 0;
      return;
    }
  }
}
