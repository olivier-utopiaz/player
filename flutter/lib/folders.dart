// « Mes dossiers » : ta musique dans un dossier de l'ordinateur ou du téléphone
// (y compris un dossier synchronisé par iCloud pour Windows, Nextcloud, OneDrive ou Google Drive),
// parcourue dossier par dossier : Style › Artiste › Album.

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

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

/// Un élément d'un dossier : sous-dossier, morceau ou image.
class FolderEntry {
  FolderEntry(this.name, this.isDir);
  final String name;
  final bool isDir;
  bool get isAudio => !isDir && audioExtensions.contains(_ext(name));
  bool get isImage => !isDir && imageExtensions.contains(_ext(name));
}

/// Un album = un dossier qui contient des morceaux.
class FolderAlbum {
  FolderAlbum({required this.path, required this.title, required this.artist, this.genre, required this.tracks, this.cover});
  final String path;
  final String title;
  final String artist;
  final String? genre;
  final List<String> tracks;
  final String? cover;
}

/// « 01 - Titre.mp3 » devient « Titre ».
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

  /// Pochettes choisies à la main, par dossier d'album.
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
  /// Dossier Nextcloud (adresse WebDAV) plutôt que dossier de l'appareil.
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

  /// Choisir un dossier de musique.
  Future<String?> pick() async {
    if (Platform.isAndroid) {
      // Android : accès aux morceaux et aux pochettes du téléphone.
      final statuses = await [Permission.audio, Permission.photos, Permission.storage].request();
      if (!statuses.values.any((s) => s.isGranted || s.isLimited)) {
        return "Player n'a pas l'autorisation de lire ta musique. Autorise‑la dans les réglages d'Android.";
      }
    }
    final path = await FilePicker.getDirectoryPath(dialogTitle: 'Choisis ton dossier de musique');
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
    if (account != null && !roots.any((r) => r.startsWith(account.server))) nextcloud.forget(account.id);
    prefs.setStringList('music-folders', roots);
    _listings.removeWhere((k, _) => k.startsWith(root));
    notifyListeners();
  }

  List<FolderEntry>? cached(String path) => _listings[path];

  /// Liste un seul dossier (sans descendre dans les sous-dossiers).
  Future<List<FolderEntry>> list(String path, {bool refresh = false}) async {
    if (!refresh && _listings[path] != null) return _listings[path]!;
    if (isRemote(path)) {
      final remote = await nextcloud.list(path);
      if (remote == null) return _listings[path] ?? [];
      _listings[path] = remote;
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

  /// L'album correspondant à un dossier qui contient des morceaux : Style › Artiste › Album › (CD 1).
  FolderAlbum album(String path, List<FolderEntry> entries) {
    final remote = isRemote(path);
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).map((p) => remote ? Uri.decodeComponent(p) : p).toList();
    // On ne lit le classement qu'à l'intérieur du dossier choisi.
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

  /// Pochette d'un dossier affiché en vignette : on n'ouvre ce dossier qu'au moment où la vignette apparaît.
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
