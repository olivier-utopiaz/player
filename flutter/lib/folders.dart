// "My folders": your music in a folder on the computer or the phone
// (including a folder synced by a cloud app: OneDrive, Google Drive, iCloud, Nextcloud…),
// browsed folder by folder: Genre › Artist › Album.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'l10n/l10n.dart';
import 'models.dart';
import 'nextcloud.dart';
import 'player.dart';
import 'stores.dart';

const audioExtensions = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'aiff', 'aif', 'wma', 'alac', 'm4b'};
const imageExtensions = {'jpg', 'jpeg', 'png', 'webp'};

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

/// An item in a folder: subfolder, track or image.
class FolderEntry {
  FolderEntry(this.name, this.isDir);
  final String name;
  final bool isDir;

  List<Object> toJson() => [name, isDir];
  static FolderEntry? fromJson(Object? j) =>
      j is List && j.length == 2 && j[0] is String && j[1] is bool ? FolderEntry(j[0] as String, j[1] as bool) : null;
  bool get isAudio => !isDir && audioExtensions.contains(_ext(name));
  bool get isImage => !isDir && imageExtensions.contains(_ext(name));
}

/// An album = a folder that contains tracks.
class FolderAlbum {
  FolderAlbum({required this.path, required this.title, required this.artist, this.genre, required this.tracks, this.cover});
  final String path;
  final String title;
  final String artist;
  final String? genre;
  final List<String> tracks;
  final String? cover;
}

/// "01 - Title.mp3" becomes "Title".
String trackTitle(String file) {
  final i = file.lastIndexOf('.');
  final base = i < 0 ? file : file.substring(0, i);
  final cleaned = base.replaceFirst(RegExp(r'^\d{1,3}([\s._-]+|$)'), '').trim();
  return cleaned.isEmpty ? base : cleaned;
}

final folders = FolderLibrary();

class FolderLibrary extends ChangeNotifier {
  List<String> roots = [];
  final Map<String, List<FolderEntry>> _listings = {};
  /// Nextcloud folders read from the disk cache at launch: shown right away, then read again from the server once.
  final Set<String> _stale = {};
  final Map<String, String> covers = {};
  final Set<String> _lookups = {};

  /// Covers picked by hand, per album folder.
  Map<String, String> coverOverrides = {};

  void setCoverOverride(String path, String src) {
    coverOverrides[path] = src;
    covers[path] = src;
    prefs.setString('cover-overrides', jsonEncode(coverOverrides));
    prefs.setString('folder-covers', jsonEncode(covers));
    notifyListeners();
  }

  void load() {
    roots = prefs.getStringList('music-folders') ?? [];
    try {
      coverOverrides = Map<String, String>.from(jsonDecode(prefs.getString('cover-overrides') ?? '{}') as Map);
    } catch (_) {}
    try {
      covers.addAll(Map<String, String>.from(jsonDecode(prefs.getString('folder-covers') ?? '{}') as Map));
    } catch (_) {}
    _loadRemoteCache();
  }

  // MARK: Nextcloud cache

  /// The Nextcloud folders already browsed are kept on disk (names only, no file content),
  /// so the albums show at once after a restart, even before the server answers or without network.
  Future<File> _cacheFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}nextcloud-folders.json');
  }

  Future<void> _loadRemoteCache() async {
    try {
      final f = await _cacheFile();
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString());
      if (data is! Map) return;
      data.forEach((k, v) {
        if (k is! String || v is! List || !roots.any((r) => isRemote(r) && k.startsWith(r))) return;
        if (_listings.containsKey(k)) return;
        _listings[k] = v.map(FolderEntry.fromJson).whereType<FolderEntry>().toList();
        _stale.add(k);
      });
      notifyListeners();
    } catch (_) {}
  }

  /// After signing in to Nextcloud again: every folder of that server already known is read again
  /// from the server the next time it is opened.
  void markRemoteStale(bool Function(String url) covers) {
    _stale.addAll(_listings.keys.where((k) => isRemote(k) && covers(k)));
  }

  Timer? _cacheTimer;

  /// Written a few seconds after the last change, not at each folder opened.
  void _saveRemoteCache() {
    _cacheTimer?.cancel();
    _cacheTimer = Timer(const Duration(seconds: 3), () async {
      try {
        final remote = {
          for (final e in _listings.entries)
            if (isRemote(e.key) && !(e.value.isEmpty && _stale.contains(e.key))) e.key: [for (final x in e.value) x.toJson()]
        };
        final f = await _cacheFile();
        await f.parent.create(recursive: true);
        await f.writeAsString(jsonEncode(remote));
      } catch (_) {}
    });
  }

  static String sep = Platform.pathSeparator;
  /// Nextcloud folder (WebDAV address) rather than a folder on the device.
  static bool isRemote(String path) => path.startsWith('http');
  static String join(String a, String b) {
    if (isRemote(a)) return a.endsWith('/') ? '$a${Uri.encodeComponent(b)}' : '$a/${Uri.encodeComponent(b)}';
    return a.endsWith(sep) ? '$a$b' : '$a$sep$b';
  }

  static String nameOf(String path) {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).toList();
    final last = parts.isEmpty ? path : parts.last;
    return isRemote(path) ? Uri.decodeComponent(last) : last;
  }

  Future<void> addRoot(String root) async {
    if (!roots.contains(root)) {
      roots.add(root);
      await prefs.setStringList('music-folders', roots);
      notifyListeners();
    }
  }

  /// Choose a music folder.
  Future<String?> pick() async {
    if (Platform.isAndroid) {
      // Android: access to the phone's tracks and covers.
      final statuses = await [Permission.audio, Permission.photos, Permission.storage].request();
      if (!statuses.values.any((s) => s.isGranted || s.isLimited)) {
        return tr.musicPermissionDenied;
      }
    }
    final path = await FilePicker.getDirectoryPath(dialogTitle: tr.chooseMusicFolder);
    if (path == null) return null;
    if (!roots.contains(path)) {
      roots.add(path);
      prefs.setStringList('music-folders', roots);
      notifyListeners();
    }
    return null;
  }

  void remove(String root) {
    roots.remove(root);
    final account = isRemote(root) ? nextcloud.accountFor(root) : null;
    if (account != null && !roots.any(account.covers)) nextcloud.forget(account.id);
    prefs.setStringList('music-folders', roots);
    _listings.removeWhere((k, _) => k.startsWith(root));
    _stale.removeWhere((k) => k.startsWith(root));
    if (isRemote(root)) _saveRemoteCache();
    notifyListeners();
  }

  List<FolderEntry>? cached(String path) => _listings[path];

  /// Lists a single folder (without going down into subfolders).
  Future<List<FolderEntry>> list(String path, {bool refresh = false}) async {
    final known = _listings[path];
    // A folder from the disk cache is shown at once and read again from the server, once.
    if (!refresh && known != null && !_stale.remove(path)) return known;
    if (isRemote(path)) {
      final remote = await nextcloud.list(path);
      if (remote == null) {
        // Server unreachable or connection to redo: what is known is kept (read again after the wait:
        // the disk cache or another request may have filled it in the meantime).
        final now = _listings[path];
        if (now != null && now.isNotEmpty) return now;
        // Nothing known: an empty folder is shown instead of an endless wait, and it is asked again next time.
        _stale.add(path);
        if (now == null) {
          _listings[path] = [];
          notifyListeners();
        }
        return now ?? [];
      }
      _listings[path] = remote;
      _saveRemoteCache();
      notifyListeners();
      return remote;
    }
    final out = <FolderEntry>[];
    try {
      await for (final e in Directory(path).list(followLinks: false)) {
        final name = nameOf(e.path);
        if (name.startsWith('.')) continue;
        final entry = FolderEntry(name, e is Directory);
        if (entry.isDir || entry.isAudio || entry.isImage) out.add(entry);
      }
    } catch (_) {}
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _listings[path] = out;
    notifyListeners();
    return out;
  }

  /// The album matching a folder that contains tracks: Genre › Artist › Album › (CD 1).
  FolderAlbum album(String path, List<FolderEntry> entries) {
    final remote = isRemote(path);
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).map((p) => remote ? Uri.decodeComponent(p) : p).toList();
    // We only read the hierarchy inside the chosen folder.
    final root = roots.where((r) => path.startsWith(r)).fold<String>('', (a, b) => b.length > a.length ? b : a);
    final rootDepth = root.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).length;
    final inside = parts.length > rootDepth ? parts.sublist(rootDepth) : <String>[];
    var title = inside.isNotEmpty ? inside.removeLast() : nameOf(path);
    if (RegExp(r'^(cd|disc|disque|disk)\s*\d+$', caseSensitive: false).hasMatch(title) && inside.isNotEmpty) {
      title = '${inside.removeLast()} ($title)';
    }
    final artist = inside.isNotEmpty ? inside.removeLast() : '';
    final genre = inside.isNotEmpty ? inside.removeLast() : null;
    final pics = entries.where((e) => e.isImage).map((e) => e.name).toList();
    String? cover;
    if (pics.isNotEmpty) {
      final preferred = pics.where((n) => ['cover', 'folder', 'front', 'album'].any((k) => n.toLowerCase().contains(k)));
      cover = join(path, preferred.isNotEmpty ? preferred.first : pics.first);
    }
    return FolderAlbum(
      path: path,
      title: title,
      artist: artist,
      genre: genre,
      tracks: entries.where((e) => e.isAudio).map((e) => join(path, e.name)).toList(),
      cover: coverOverrides[path] ?? cover ?? ((covers[path]?.isNotEmpty ?? false) ? covers[path] : null),
    );
  }

  List<Media> items(FolderAlbum a) => [
        for (final t in a.tracks)
          Media(
            id: 'dossier-$t',
            kind: MediaKind.track,
            title: trackTitle(nameOf(t)),
            subtitle: a.artist.isEmpty ? a.title : '${a.artist} · ${a.title}',
            url: t,
            artwork: a.cover,
          )
      ];

  /// Cover of a folder shown as a thumbnail: we only open that folder when the thumbnail appears.
  String? cover(String path) {
    final o = coverOverrides[path];
    if (o != null) return o;
    final c = covers[path];
    if (c != null) return c.isEmpty ? null : c;
    if (_lookups.add(path)) _findCover(path);
    return null;
  }

  Future<void> _findCover(String path) async {
    final entries = await list(path);
    var found = '';
    final pics = entries.where((e) => e.isImage).toList();
    if (pics.isNotEmpty) {
      found = join(path, pics.first.name);
    } else if (entries.any((e) => e.isAudio)) {
      final a = album(path, entries);
      found = await AlbumCoverFinder.cover(a.artist, a.title) ?? '';
    }
    covers[path] = found;
    prefs.setString('folder-covers', jsonEncode(covers));
    notifyListeners();
  }
}
