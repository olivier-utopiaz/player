// "My folders": your music in a folder on the computer or the phone
// (including a folder synced by a cloud app: OneDrive, Google Drive, iCloud, Nextcloud…),
// browsed folder by folder: Genre › Artist › Album.

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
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
  final Map<String, String> covers = {};
  final Set<String> _lookups = {};

  /// Every album found in the chosen folders, for the record crate (a new list each time it changes).
  List<FolderAlbum> albums = [];
  bool scanning = false;
  /// Goes up when the folders change: a search started before that gives up.
  int _scan = 0;
  /// The crate is in use: a folder added later must show up in it too.
  bool _wanted = false;

  /// What the last search found, kept so that the crate opens at once, even offline.
  File get _albumsFile => File('${dataFolder.path}${Platform.pathSeparator}.albums-dossiers.json');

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
      _rootsChanged(added: true);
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
      _rootsChanged(added: true);
      notifyListeners();
    }
    return null;
  }

  void remove(String root) {
    roots.remove(root);
    final account = isRemote(root) ? nextcloud.accountFor(root) : null;
    if (account != null && !roots.any(account.covers)) nextcloud.forget(account.id);
    prefs.setStringList('music-folders', roots);
    // With the separator, so that removing "Music" leaves "Music 2" alone.
    _listings.removeWhere((k, _) => _inside(k, root));
    albums = albums.where((a) => roots.any((r) => _inside(a.path, r))).toList();
    _rootsChanged();
    notifyListeners();
  }

  static bool _inside(String path, String folder) => path == folder || path.startsWith(join(folder, ''));

  List<FolderEntry>? cached(String path) => _listings[path];

  /// Lists a single folder (without going down into subfolders).
  Future<List<FolderEntry>> list(String path, {bool refresh = false}) async {
    if (!refresh && _listings[path] != null) return _listings[path]!;
    final read = await _read(path);
    // A server that does not answer: we keep what we know.
    if (read == null && isRemote(path)) return _listings[path] ?? [];
    final out = _listings[path] = read ?? [];
    notifyListeners();
    return out;
  }

  /// Reads a folder. Null if it cannot be read (server not responding, SD card removed).
  Future<List<FolderEntry>?> _read(String path) async {
    if (isRemote(path)) return nextcloud.list(path);
    final out = <FolderEntry>[];
    try {
      await for (final e in Directory(path).list(followLinks: false)) {
        final name = nameOf(e.path);
        if (name.startsWith('.')) continue;
        final entry = FolderEntry(name, e is Directory);
        if (entry.isDir || entry.isAudio || entry.isImage) out.add(entry);
      }
    } catch (_) {
      return null;
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  // MARK: Every album

  /// A search in progress is about the previous folders: it gives up, and a new one starts.
  void _rootsChanged({bool added = false}) {
    _scan++;
    if (!scanning && !(added && _wanted)) return;
    scanning = false;
    scanAlbums();
  }

  /// Goes through the chosen folders to find every album. The last result is shown right away;
  /// the first time, the albums show up as they are found.
  Future<void> scanAlbums() async {
    if (scanning) return;
    scanning = _wanted = true;
    final scan = ++_scan;
    final known = await _knownAlbums();
    if (scan != _scan) return;
    if (albums.isEmpty) albums = _albumsOf(known);
    final first = albums.isEmpty;
    notifyListeners();

    final found = <String, List<FolderEntry>>{};
    final seen = <String>{};
    var level = [...roots];
    var shown = DateTime.now();
    // Level by level, a few folders at a time so as not to flood a server. The depth limit is a safety net.
    for (var depth = 0; depth < 12 && level.isNotEmpty; depth++) {
      final next = <String>[];
      for (var i = 0; i < level.length; i += 6) {
        final paths = level.skip(i).take(6).where(seen.add).toList();
        final read = await Future.wait(paths.map(_read));
        if (scan != _scan) return;
        for (final (j, entries) in read.indexed) {
          final path = paths[j];
          if (entries == null) {
            // Unreadable for now (offline…): its known albums stay in the crate.
            found.addAll({for (final k in known.entries) if (_inside(k.key, path)) k.key: k.value});
            continue;
          }
          _listings[path] = entries;
          if (entries.any((e) => e.isAudio)) found[path] = entries;
          next.addAll([for (final e in entries) if (e.isDir) join(path, e.name)]);
        }
        if (first && found.isNotEmpty && DateTime.now().difference(shown) > const Duration(milliseconds: 500)) {
          shown = DateTime.now();
          albums = _albumsOf(found);
          notifyListeners();
        }
      }
      level = next;
    }
    // Saved before the search ends, so that two searches never write the file together.
    try {
      await _albumsFile.writeAsString(jsonEncode({
        for (final f in found.entries) f.key: [for (final e in f.value) if (!e.isDir) e.name],
      }));
    } catch (_) {}
    if (scan != _scan) return;
    albums = _albumsOf(found);
    scanning = false;
    notifyListeners();
  }

  List<FolderAlbum> _albumsOf(Map<String, List<FolderEntry>> found) => [for (final f in found.entries) album(f.key, f.value)];

  /// Album folders and their files, as found by the last search.
  Future<Map<String, List<FolderEntry>>> _knownAlbums() async {
    try {
      final saved = jsonDecode(await _albumsFile.readAsString()) as Map<String, dynamic>;
      return {
        for (final f in saved.entries)
          if (roots.any((r) => _inside(f.key, r))) f.key: [for (final name in f.value as List) FolderEntry(name as String, false)],
      };
    } catch (_) {
      return {};
    }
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

  /// `cover`: the current one, when the album was read a while ago.
  List<Media> items(FolderAlbum a, {String? cover}) => [
        for (final t in a.tracks)
          Media(
            id: 'dossier-$t',
            kind: MediaKind.track,
            title: trackTitle(nameOf(t)),
            subtitle: a.artist.isEmpty ? a.title : '${a.artist} · ${a.title}',
            url: t,
            artwork: cover ?? a.cover,
          )
      ];

  /// Cover of an album of the crate: the one picked by hand, the picture in its folder, or one found online.
  String? albumCover(FolderAlbum a) => coverOverrides[a.path] ?? a.cover ?? cover(a.path);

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
