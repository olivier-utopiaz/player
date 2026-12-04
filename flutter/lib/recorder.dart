// Enregistrer une émission de radio, pendant l'écoute ou à une heure programmée (comme un magnétoscope).
// Les fichiers sont rangés dans le dossier de Player, sous « Enregistrements ».

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'models.dart';
import 'notify.dart';
import 'player.dart';
import 'stores.dart';
import 'ui.dart';

class Recording {
  Recording(this.file, this.station, this.stationUrl, this.start, this.duration, this.image);
  Recording.fromJson(Map<String, dynamic> j)
      : file = j['file'] as String,
        station = j['station'] as String,
        stationUrl = j['stationUrl'] as String,
        start = DateTime.parse(j['start'] as String),
        duration = Duration(seconds: j['duration'] as int),
        image = j['image'] as String?;

  final String file, station, stationUrl;
  final DateTime start;
  final Duration duration;
  final String? image;

  String get path => '${recorder.folder.path}${Platform.pathSeparator}$file';
  String get title => '$station, ${frenchDate(start)}';
  Media get media => Media(id: 'enregistrement-$file', kind: MediaKind.episode, title: title, subtitle: 'Enregistrement', url: path, artwork: image, duration: duration);

  Map<String, dynamic> toJson() =>
      {'file': file, 'station': station, 'stationUrl': stationUrl, 'start': start.toIso8601String(), 'duration': duration.inSeconds, 'image': image};
}

class ScheduledRecording {
  ScheduledRecording(this.stationUrl, this.station, this.start, this.minutes) : id = '${DateTime.now().microsecondsSinceEpoch}';
  ScheduledRecording.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        stationUrl = j['stationUrl'] as String,
        station = j['station'] as String,
        start = DateTime.parse(j['start'] as String),
        minutes = j['minutes'] as int;
  final String id, stationUrl, station;
  final DateTime start;
  final int minutes;
  Map<String, dynamic> toJson() => {'id': id, 'stationUrl': stationUrl, 'station': station, 'start': start.toIso8601String(), 'minutes': minutes};
}

String frenchDate(DateTime d) {
  const days = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
  const months = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
  return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}, ${d.hour}h${d.minute.toString().padLeft(2, '0')}';
}

final recorder = Recorder();

class Recorder extends ChangeNotifier {
  List<Recording> recordings = [];
  List<ScheduledRecording> scheduled = [];
  Station? activeStation;
  DateTime? activeStart;
  int activeBytes = 0;
  String? message;

  StreamSubscription<List<int>>? _sub;
  IOSink? _sink;
  String? _file;
  Timer? _stopTimer;

  Directory get folder => Directory('${dataFolder.path}${Platform.pathSeparator}Enregistrements');
  File get _index => File('${folder.path}${Platform.pathSeparator}.enregistrements.json');

  bool get isRecording => activeStation != null;
  bool isRecordingStation(Station s) => activeStation?.url == s.url;

  void load() {
    try {
      recordings = (jsonDecode(_index.readAsStringSync()) as List)
          .map((e) => Recording.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((r) => File(r.path).existsSync())
          .toList();
    } catch (_) {}
    try {
      scheduled = (jsonDecode(prefs.getString('recordings-scheduled') ?? '[]') as List)
          .map((e) => ScheduledRecording.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((r) => r.start.add(Duration(minutes: r.minutes)).isAfter(DateTime.now()))
          .toList();
    } catch (_) {}
    Timer.periodic(const Duration(seconds: 15), (_) => _checkScheduled());
  }

  Future<void> start(Station s, {int? minutes}) async {
    if (isRecording) {
      message = 'Un enregistrement est déjà en cours.';
      notifyListeners();
      return;
    }
    var url = s.url;
    final lower = url.toLowerCase();
    if (lower.endsWith('.pls') || lower.endsWith('.m3u')) {
      final text = await Net.getText(url) ?? '';
      for (var line in text.split(RegExp(r'\r?\n'))) {
        line = line.trim();
        final eq = line.indexOf('=');
        if (line.toLowerCase().startsWith('file') && eq > 0) line = line.substring(eq + 1);
        if (line.startsWith('http')) {
          url = line;
          break;
        }
      }
    }
    if (url.toLowerCase().contains('.m3u8')) {
      message = '${s.cleanTitle} diffuse par petits morceaux (HLS) : Player ne sait pas encore l\'enregistrer.';
      notifyListeners();
      return;
    }
    try {
      await folder.create(recursive: true);
      final res = await http.Client().send(http.Request('GET', Uri.parse(url))..headers['User-Agent'] = 'Player');
      final type = (res.headers['content-type'] ?? '').toLowerCase();
      final ext = type.contains('aac') || type.contains('mp4') ? 'aac' : type.contains('ogg') ? 'ogg' : 'mp3';
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final slug = s.cleanTitle.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-');
      _file = '$slug-${now.year}-${two(now.month)}-${two(now.day)}-${two(now.hour)}h${two(now.minute)}.$ext';
      _sink = File('${folder.path}${Platform.pathSeparator}$_file').openWrite();
      activeStation = s;
      activeStart = now;
      activeBytes = 0;
      notifyListeners();
      var last = DateTime.now();
      _sub = res.stream.listen((chunk) {
        _sink?.add(chunk);
        activeBytes += chunk.length;
        if (DateTime.now().difference(last).inSeconds >= 1) {
          last = DateTime.now();
          notifyListeners();
        }
      }, onDone: () => _finish(error: 'L\'enregistrement s\'est arrêté : la radio ne répond plus.'), onError: (_) => _finish(error: 'L\'enregistrement s\'est arrêté.'));
      if (minutes != null) _stopTimer = Timer(Duration(minutes: minutes), stop);
    } catch (_) {
      message = '${s.cleanTitle} ne répond pas pour le moment.';
      notifyListeners();
    }
  }

  void stop() => _finish();

  Future<void> _finish({String? error}) async {
    final s = activeStation, start = activeStart, file = _file;
    if (s == null || start == null || file == null) return;
    activeStation = null;
    _stopTimer?.cancel();
    await _sub?.cancel();
    await _sink?.close();
    _sub = null;
    _sink = null;
    if (activeBytes > 16000) {
      recordings.insert(0, Recording(file, s.cleanTitle, s.url, start, DateTime.now().difference(start), s.hasLogo ? s.image : null));
      _save();
    } else {
      try {
        File('${folder.path}${Platform.pathSeparator}$file').deleteSync();
      } catch (_) {}
    }
    if (error != null) message = error;
    notifyListeners();
  }

  void delete(Recording r) {
    try {
      File(r.path).deleteSync();
    } catch (_) {}
    recordings.remove(r);
    _save();
    notifyListeners();
  }

  void _save() {
    try {
      _index.writeAsStringSync(jsonEncode(recordings.map((r) => r.toJson()).toList()));
    } catch (_) {}
  }

  // Programmation

  void schedule(Station s, DateTime at, int minutes) {
    scheduled.add(ScheduledRecording(s.url, s.cleanTitle, at, minutes));
    scheduled.sort((a, b) => a.start.compareTo(b.start));
    _saveScheduled();
    notifier.ask();
    notifyListeners();
  }

  void unschedule(ScheduledRecording r) {
    scheduled.remove(r);
    _saveScheduled();
    notifyListeners();
  }

  void _saveScheduled() => prefs.setString('recordings-scheduled', jsonEncode(scheduled.map((r) => r.toJson()).toList()));

  void _checkScheduled() {
    final due = scheduled.where((r) => !r.start.isAfter(DateTime.now())).firstOrNull;
    if (due == null) return;
    scheduled.remove(due);
    _saveScheduled();
    final left = due.start.add(Duration(minutes: due.minutes)).difference(DateTime.now()).inMinutes;
    final s = stations.list.where((x) => x.url == due.stationUrl).firstOrNull;
    if (left > 0 && s != null) {
      notifier.show('Enregistrement de ${s.cleanTitle}', 'Il commence maintenant, pour $left minutes.');
      start(s, minutes: left);
    }
    notifyListeners();
  }
}

// MARK: Écrans

class RecordingsPage extends StatelessWidget {
  const RecordingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Enregistrements'), actions: [
        IconButton(tooltip: 'Programmer un enregistrement', icon: const Icon(Icons.edit_calendar), onPressed: () => scheduleRecording(context)),
      ]),
      body: ListenableBuilder(
        listenable: recorder,
        builder: (context, _) {
          final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
          if (!recorder.isRecording && recorder.recordings.isEmpty && recorder.scheduled.isEmpty) {
            return EmptyState(
              icon: Icons.fiber_manual_record_outlined,
              title: 'Aucun enregistrement',
              text: 'Enregistre une émission pendant que tu l\'écoutes (menu du grand lecteur), ou programme‑la comme un magnétoscope.',
              actions: [FilledButton.icon(onPressed: () => scheduleRecording(context), icon: const Icon(Icons.edit_calendar), label: const Text('Programmer'))],
            );
          }
          return ListView(children: [
            if (recorder.isRecording) ...[
              const SectionHeader('En cours'),
              ListTile(
                leading: Art(url: recorder.activeStation!.hasLogo ? recorder.activeStation!.image : null, label: recorder.activeStation!.cleanTitle),
                title: Text(recorder.activeStation!.cleanTitle),
                subtitle: Text('${formatDuration(DateTime.now().difference(recorder.activeStart!))} · ${(recorder.activeBytes / 1e6).toStringAsFixed(1)} Mo'),
                trailing: FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: recorder.stop, child: const Text('Arrêter')),
              ),
            ],
            if (recorder.scheduled.isNotEmpty) ...[
              const SectionHeader('Programmés'),
              for (final r in recorder.scheduled)
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text(r.station),
                  subtitle: Text('${frenchDate(r.start)} · ${r.minutes} min'),
                  trailing: IconButton(tooltip: 'Annuler', icon: const Icon(Icons.close), onPressed: () => recorder.unschedule(r)),
                ),
            ],
            if (recorder.recordings.isNotEmpty) ...[
              const SectionHeader('Enregistrées'),
              for (final r in recorder.recordings)
                ListTile(
                  leading: Art(url: r.image, label: r.station),
                  title: Text(r.title, maxLines: 2),
                  subtitle: Text(shortDuration(r.duration)),
                  onTap: () => player.playQueue([r.media]),
                  trailing: IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline), onPressed: () => recorder.delete(r)),
                ),
            ],
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Les fichiers sont dans le dossier de Player, sous « Enregistrements ». Pour un enregistrement programmé, laisse Player ouvert.', style: muted),
            ),
          ]);
        },
      ),
    );
  }
}

Future<void> scheduleRecording(BuildContext context) async {
  final list = [...stations.favoriteStations, ...stations.list.where((s) => !stations.isFavorite(s))];
  if (list.isEmpty) return;
  var station = list.firstWhere((s) => s.url == player.current?.station?.url, orElse: () => list.first);
  var when = DateTime.now().add(const Duration(hours: 1));
  var minutes = 60;
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: const Text('Programmer un enregistrement'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            initialValue: station.url,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Radio'),
            items: [for (final s in list) DropdownMenuItem(value: s.url, child: Text(s.cleanTitle, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => station = list.firstWhere((s) => s.url == v)),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(frenchDate(when)),
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: when, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 60)));
              if (d == null || !context.mounted) return;
              final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(when));
              if (t == null) return;
              set(() => when = DateTime(d.year, d.month, d.day, t.hour, t.minute));
            },
          ),
          DropdownButtonFormField<int>(
            initialValue: minutes,
            decoration: const InputDecoration(labelText: 'Durée'),
            items: [for (final m in [15, 30, 45, 60, 90, 120, 180]) DropdownMenuItem(value: m, child: Text(m < 60 ? '$m min' : '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60}'}'))],
            onChanged: (v) => set(() => minutes = v ?? 60),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              recorder.schedule(station, when, minutes);
              Navigator.pop(context);
            },
            child: const Text('Programmer'),
          ),
        ],
      ),
    ),
  );
}
