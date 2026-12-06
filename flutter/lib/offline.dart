// Écoute hors ligne : épisodes et morceaux copiés sur l'appareil.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'l10n/l10n.dart';
import 'nextcloud.dart';
import 'player.dart';
import 'stores.dart';

final downloads = OfflineStore();

class OfflineStore extends ChangeNotifier {
  /// id du média → nom du fichier.
  Map<String, String> files = {};
  /// id du média → avancement (0…1).
  final Map<String, double> progress = {};
  String? lastError;

  Directory get folder => Directory('${dataFolder.path}${Platform.pathSeparator}Hors ligne');

  void load() {
    try {
      files = Map<String, String>.from(jsonDecode(prefs.getString('offline-files') ?? '{}') as Map);
      files.removeWhere((_, name) => !File(_path(name)).existsSync());
    } catch (_) {}
  }

  String _path(String name) => '${folder.path}${Platform.pathSeparator}$name';

  String? localPath(String id) {
    final name = files[id];
    if (name == null) return null;
    final p = _path(name);
    return File(p).existsSync() ? p : null;
  }

  bool isDownloaded(String id) => localPath(id) != null;
  bool isDownloading(String id) => progress.containsKey(id);

  int get totalSize => files.values.fold(0, (a, n) {
        final f = File(_path(n));
        return a + (f.existsSync() ? f.lengthSync() : 0);
      });

  /// Télécharge une liste, un fichier après l'autre.
  Future<void> download(List<Media> items) async {
    final todo = items.where((m) => m.kind != MediaKind.radio && !isDownloaded(m.id) && !isDownloading(m.id)).toList();
    if (todo.isEmpty) return;
    for (final m in todo) {
      progress[m.id] = 0;
    }
    notifyListeners();
    await folder.create(recursive: true);
    for (final m in todo) {
      if (!progress.containsKey(m.id)) continue;
      await _fetch(m);
    }
  }

  Future<void> _fetch(Media m) async {
    final client = http.Client();
    try {
      var ext = m.url.split('?').first.split('.').last.toLowerCase();
      if (ext.length > 5 || ext.contains('/')) ext = 'mp3';
      final name = '${m.id.hashCode.toUnsigned(32).toRadixString(16)}-${m.id.length}.$ext';
      final dest = File(_path(name));
      if (m.isLocal) {
        await File(m.url).copy(dest.path);
      } else {
        final req = http.Request('GET', Uri.parse(m.url))..headers.addAll({...?nextcloud.headersFor(m.url), 'User-Agent': 'Player'});
        final res = await client.send(req);
        if (res.statusCode >= 400) throw Exception();
        final total = res.contentLength ?? 0;
        var got = 0;
        final sink = dest.openWrite();
        var last = DateTime.now();
        await for (final chunk in res.stream) {
          if (!progress.containsKey(m.id)) {
            await sink.close();
            await dest.delete();
            return;
          }
          sink.add(chunk);
          got += chunk.length;
          if (total > 0 && DateTime.now().difference(last).inMilliseconds > 400) {
            last = DateTime.now();
            progress[m.id] = got / total;
            notifyListeners();
          }
        }
        await sink.close();
      }
      files[m.id] = name;
      prefs.setString('offline-files', jsonEncode(files));
    } catch (_) {
      lastError = tr.downloadFailed(m.title);
    } finally {
      client.close();
      progress.remove(m.id);
      notifyListeners();
    }
  }

  void cancel(String id) {
    progress.remove(id);
    notifyListeners();
  }

  void remove(Iterable<String> ids) {
    for (final id in ids) {
      final name = files.remove(id);
      if (name != null) {
        try {
          File(_path(name)).deleteSync();
        } catch (_) {}
      }
    }
    prefs.setString('offline-files', jsonEncode(files));
    notifyListeners();
  }

  void removeAll() => remove(files.keys.toList());
}
