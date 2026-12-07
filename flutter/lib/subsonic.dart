// Subsonic client: Bandcamp (your purchased collection, API opened in beta in July 2026),
// Navidrome, Gonic, Airsonic… Same behavior as Player for Mac and iPhone (Subsonic.swift).
//
// Bandcamp quirks, measured on the real server
// (https://github.com/cenobitedk/bandcamp-subsonic-spec):
// - token authentication only (t = md5(password + salt));
// - "ping" does not check the password: we test with getMusicFolders;
// - a wrong username gives an empty HTTP 500 error;
// - the .view suffix is required for getPlaylist;
// - IDs have a prefix (a: album, t: single track, pl: playlist);
// - the stream is an MP3 served through a redirect, and so is the cover.

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'l10n/l10n.dart';
import 'player.dart';
import 'stores.dart';
import 'vault.dart';

class SubsonicAlbum {
  const SubsonicAlbum({required this.id, required this.title, required this.artist, this.year, this.coverArt, this.genre, this.songCount});

  final String id, title, artist;
  final int? year, songCount;
  final String? coverArt, genre;
}

class SubsonicTrack {
  const SubsonicTrack({required this.id, required this.title, required this.artist, required this.album, this.index, this.duration, this.coverArt});

  final String id, title, artist, album;
  final int? index;
  final Duration? duration;
  final String? coverArt;
}

class SubsonicPlaylist {
  const SubsonicPlaylist({required this.id, required this.name, required this.songCount, this.coverArt});

  final String id, name;
  final int songCount;
  final String? coverArt;
}

enum SubsonicState { signedOut, connecting, ready, failed }

/// Error from a call, with the message to show.
class SubsonicError {
  const SubsonicError(this.kind, [this.detail = '']);
  final SubsonicErrorKind kind;
  final String detail;

  String message(String server) => switch (kind) {
        SubsonicErrorKind.badLogin => tr.subsonicBadLogin(server),
        SubsonicErrorKind.unreachable => tr.subsonicUnreachable(server),
        SubsonicErrorKind.server => '$server : $detail',
        SubsonicErrorKind.unsupported => tr.subsonicUnsupported(server),
      };
}

enum SubsonicErrorKind { badLogin, unreachable, server, unsupported }

final subsonic = SubsonicLibrary();

class SubsonicLibrary extends ChangeNotifier {
  static const bandcampServer = 'https://bandcamp.com/api/subsonic';

  /// Bandcamp fan settings page, where the Subsonic credentials are created.
  static final bandcampSettings = Uri.parse('https://bandcamp.com/settings?pane=fan');


  SubsonicState state = SubsonicState.signedOut;
  String? error;
  List<SubsonicAlbum> albums = [];
  List<SubsonicPlaylist> playlists = [];
  bool loading = false;

  String? _password;

  /// One salt per launch: cover URLs stay the same and get cached.
  String _salt = _newSalt();

  String get server => prefs.getString('subsonic-server') ?? '';
  String get username => prefs.getString('subsonic-user') ?? '';

  /// Some servers (LDAP) refuse the token: we then fall back to the hex-encoded password.
  bool get _plainAuth => prefs.getBool('subsonic-plain-auth') ?? false;

  bool get isConfigured => server.isNotEmpty && username.isNotEmpty && _password != null;
  bool get isBandcamp => Uri.tryParse(server)?.host.endsWith('bandcamp.com') ?? false;

  /// Display name: "Bandcamp", or the server name (Navidrome…).
  String get displayName {
    if (isBandcamp) return 'Bandcamp';
    final host = Uri.tryParse(server)?.host ?? '';
    return host.isEmpty ? tr.subsonicServer : host;
  }

  /// At launch: reads the password from the vault again, then connects in the background.
  Future<void> load() async {
    if (server.isEmpty || username.isEmpty) return;
    try {
      _password = await vault.read('subsonic-password');
    } catch (_) {}
    if (isConfigured) start();
  }

  // MARK: Connection

  /// Saves the credentials then connects. Returns an error message, or null if all is well.
  Future<String?> connect({required String server, required String username, required String password}) async {
    var s = server.trim();
    if (s.isNotEmpty && !s.contains('://')) s = 'https://$s';
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith('/rest')) s = s.substring(0, s.length - 5);
    if ((Uri.tryParse(s)?.host ?? '').isEmpty) return tr.invalidServer;
    await prefs.setString('subsonic-server', s);
    await prefs.setString('subsonic-user', username.trim());
    await prefs.setBool('subsonic-plain-auth', false);
    _password = password;
    await vault.write('subsonic-password', password);
    _salt = _newSalt();
    await start();
    return state == SubsonicState.failed ? error : null;
  }

  Future<void> start() async {
    if (!isConfigured) {
      _setState(SubsonicState.signedOut);
      return;
    }
    _setState(SubsonicState.connecting);
    // ping does not check the password on Bandcamp: getMusicFolders does.
    final (_, err) = await _call('getMusicFolders');
    if (err != null) {
      _setState(SubsonicState.failed, err.message(displayName));
      return;
    }
    _setState(SubsonicState.ready);
    await Future.wait([loadAlbums(), loadPlaylists()]);
  }

  Future<void> signOut() async {
    _password = null;
    await vault.delete('subsonic-password');
    await prefs.remove('subsonic-user');
    albums = [];
    playlists = [];
    _setState(SubsonicState.signedOut);
  }

  void _setState(SubsonicState s, [String? message]) {
    state = s;
    error = message;
    notifyListeners();
  }

  // MARK: Albums and playlists

  Future<void> loadAlbums() async {
    loading = true;
    notifyListeners();
    final result = <SubsonicAlbum>[];
    final seen = <String>{};
    const page = 500;
    for (var offset = 0; offset < 20000; offset += page) {
      final (r, err) = await _call('getAlbumList2', {'type': 'alphabeticalByArtist', 'size': '$page', 'offset': '$offset'});
      if (err != null) break;
      final rows = _list((r!['albumList2'] as Map?)?['album']);
      for (final m in rows) {
        final a = _album(m);
        if (a != null && seen.add(a.id)) result.add(a);
      }
      if (rows.length < page) break;
    }
    albums = result;
    loading = false;
    notifyListeners();
  }

  Future<void> loadPlaylists() async {
    final (r, err) = await _call('getPlaylists');
    if (err != null) return;
    playlists = [
      for (final m in _list((r!['playlists'] as Map?)?['playlist']))
        if (_string(m['id']) != null)
          SubsonicPlaylist(id: _string(m['id'])!, name: _string(m['name']) ?? 'Playlist', songCount: _int(m['songCount']) ?? 0, coverArt: _string(m['coverArt'])),
    ];
    notifyListeners();
  }

  Future<List<SubsonicTrack>> albumTracks(SubsonicAlbum album) async {
    final (r, err) = await _call('getAlbum', {'id': album.id});
    if (err != null) return [];
    return _list((r!['album'] as Map?)?['song']).map((m) => _track(m, album)).whereType<SubsonicTrack>().toList();
  }

  Future<List<SubsonicTrack>> playlistTracks(SubsonicPlaylist playlist) async {
    final (r, err) = await _call('getPlaylist', {'id': playlist.id});
    if (err != null) return [];
    return _list((r!['playlist'] as Map?)?['entry']).map((m) => _track(m, null)).whereType<SubsonicTrack>().toList();
  }

  /// Tracks ready to play. The "Artist · Album" subtitle is also used to search for lyrics.
  List<Media> items(List<SubsonicTrack> tracks) => [
        for (final t in tracks)
          if (streamUrl(t) case final url?)
            Media(
              id: 'sub-${t.id}',
              kind: MediaKind.track,
              title: t.title,
              subtitle: t.album.isEmpty ? t.artist : '${t.artist} · ${t.album}',
              url: url,
              artwork: t.coverArt == null ? null : coverUrl(t.coverArt!, size: 600),
              duration: t.duration,
            ),
      ];

  String? streamUrl(SubsonicTrack t) => _url('stream', params: {'id': t.id}, json: false)?.toString();

  String? coverUrl(String id, {int size = 400}) => _url('getCoverArt', params: {'id': id, 'size': '$size'}, json: false)?.toString();

  String? artworkUrl(SubsonicAlbum a, {int size = 400}) => coverUrl(a.coverArt ?? a.id, size: size);

  /// Bandcamp page of the album (a search: the API does not give the page address).
  /// There is no purchase API: we open the page, and the purchase happens on Bandcamp.
  static Uri bandcampPage(String artist, String album) =>
      Uri.https('bandcamp.com', '/search', {'q': '$artist $album'.trim(), 'item_type': 'a'});

  // MARK: Network

  Uri? _url(String method, {Map<String, String> params = const {}, bool json = true}) {
    final password = _password;
    if (password == null || server.isEmpty) return null;
    final base = Uri.tryParse('$server/rest/$method.view');
    if (base == null) return null;
    final q = <String, String>{'u': username, 'v': '1.16.1', 'c': 'Player'};
    if (_plainAuth) {
      q['p'] = 'enc:${utf8.encode(password).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
    } else {
      q['t'] = md5.convert(utf8.encode(password + _salt)).toString();
      q['s'] = _salt;
    }
    if (json) q['f'] = 'json';
    final keys = params.keys.toList()..sort();
    for (final k in keys) {
      q[k] = params[k]!;
    }
    return base.replace(queryParameters: q);
  }

  Future<(Map<String, dynamic>?, SubsonicError?)> _call(String method, [Map<String, String> params = const {}, bool retry = true]) async {
    final u = _url(method, params: params);
    if (u == null) return (null, const SubsonicError(SubsonicErrorKind.badLogin));
    http.Response r;
    try {
      r = await http.get(u).timeout(const Duration(seconds: 30));
    } catch (_) {
      return (null, const SubsonicError(SubsonicErrorKind.unreachable));
    }
    dynamic json;
    try {
      json = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {}
    final body = json is Map ? json['subsonic-response'] : null;
    if (body is! Map<String, dynamic>) {
      // Bandcamp: empty HTTP 500 = wrong credentials; {"error": true} = missing feature.
      final code = r.statusCode;
      if (code == 401 || code == 403 || (code >= 500 && r.bodyBytes.isEmpty)) return (null, const SubsonicError(SubsonicErrorKind.badLogin));
      if (json is Map && json['error'] != null) return (null, const SubsonicError(SubsonicErrorKind.unsupported));
      return (null, const SubsonicError(SubsonicErrorKind.unreachable));
    }
    if (body['status'] == 'ok') return (body, null);
    final err = body['error'] is Map ? body['error'] as Map : const {};
    final code = _int(err['code']) ?? 0;
    // 41: the server does not accept tokens. We retry with the encoded password.
    if (code == 41 && retry && !_plainAuth) {
      await prefs.setBool('subsonic-plain-auth', true);
      return _call(method, params, false);
    }
    if (code == 40) return (null, const SubsonicError(SubsonicErrorKind.badLogin));
    return (null, SubsonicError(SubsonicErrorKind.server, _string(err['message']) ?? tr.unknownError));
  }

  // MARK: JSON parsing (servers do not all return the same types)

  static String _newSalt() {
    final r = Random.secure();
    return List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// A Subsonic list can be an array, or a single object on some servers.
  static List<Map<String, dynamic>> _list(dynamic any) {
    if (any is List) return any.whereType<Map>().map(Map<String, dynamic>.from).toList();
    if (any is Map) return [Map<String, dynamic>.from(any)];
    return [];
  }

  static String? _string(dynamic any) => any is String ? any : (any is num ? '$any' : null);

  static double? _double(dynamic any) => any is num ? any.toDouble() : (any is String ? double.tryParse(any) : null);

  static int? _int(dynamic any) => _double(any)?.toInt();

  static SubsonicAlbum? _album(Map<String, dynamic> m) {
    final id = _string(m['id']);
    if (id == null) return null;
    return SubsonicAlbum(
      id: id,
      title: _string(m['name']) ?? _string(m['title']) ?? _string(m['album']) ?? tr.untitled,
      artist: _string(m['artist']) ?? '',
      year: _int(m['year']),
      coverArt: _string(m['coverArt']),
      genre: _string(m['genre']),
      songCount: _int(m['songCount']),
    );
  }

  static SubsonicTrack? _track(Map<String, dynamic> m, SubsonicAlbum? album) {
    final id = _string(m['id']);
    if (id == null || m['isDir'] == true) return null;
    final seconds = _double(m['duration']);
    return SubsonicTrack(
      id: id,
      title: _string(m['title']) ?? tr.untitled,
      artist: _string(m['artist']) ?? album?.artist ?? '',
      album: _string(m['album']) ?? album?.title ?? '',
      index: _int(m['track']),
      duration: seconds == null ? null : Duration(milliseconds: (seconds * 1000).round()),
      coverArt: _string(m['coverArt']) ?? album?.coverArt,
    );
  }
}
