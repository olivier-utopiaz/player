// Réveil en musique : heure, jours, radio, volume progressif.
// Il sonne tant que Player est ouvert (ou en arrière-plan sur Android, s'il n'a pas été fermé par le système).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'models.dart';
import 'player.dart';
import 'stores.dart';

final alarm = AlarmClock();

class AlarmClock extends ChangeNotifier {
  bool enabled = false;
  int hour = 7;
  int minute = 0;
  /// Jours de la semaine (1 = lundi … 7 = dimanche). Vide : une seule fois.
  Set<int> days = {1, 2, 3, 4, 5};
  String? stationUrl;
  bool gradual = true;
  DateTime? nextFire;
  Timer? _timer;

  void load() {
    try {
      final m = jsonDecode(prefs.getString('alarm') ?? '{}') as Map;
      enabled = m['enabled'] as bool? ?? false;
      hour = m['hour'] as int? ?? 7;
      minute = m['minute'] as int? ?? 0;
      days = ((m['days'] as List?) ?? [1, 2, 3, 4, 5]).cast<int>().toSet();
      stationUrl = m['station'] as String?;
      gradual = m['gradual'] as bool? ?? true;
    } catch (_) {}
    _schedule();
  }

  void update(void Function(AlarmClock a) change) {
    change(this);
    prefs.setString('alarm', jsonEncode({
      'enabled': enabled, 'hour': hour, 'minute': minute, 'days': days.toList(), 'station': stationUrl, 'gradual': gradual,
    }));
    _schedule();
  }

  Station? get station {
    final list = stations.list;
    return list.where((s) => s.url == stationUrl).firstOrNull ?? stations.favoriteStations.firstOrNull ?? list.firstOrNull;
  }

  DateTime? _next() {
    final now = DateTime.now();
    for (var offset = 0; offset <= 7; offset++) {
      final d = DateTime(now.year, now.month, now.day + offset, hour, minute);
      if (!d.isAfter(now)) continue;
      if (days.isEmpty || days.contains(d.weekday)) return d;
    }
    return null;
  }

  void _schedule() {
    _timer?.cancel();
    nextFire = enabled ? _next() : null;
    final fire = nextFire;
    if (fire != null) _timer = Timer(fire.difference(DateTime.now()), _ring);
    notifyListeners();
  }

  Future<void> _ring() async {
    final s = station;
    if (s != null) {
      if (gradual) await player.setVolume(player.volume);
      await player.playStation(s);
      if (gradual) player.rampVolume(const Duration(seconds: 90));
    }
    if (days.isEmpty) {
      update((a) => a.enabled = false);
    } else {
      _schedule();
    }
  }

  String? get nextText {
    final d = nextFire;
    if (d == null) return null;
    const names = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
    final now = DateTime.now();
    final time = '${d.hour}:${d.minute.toString().padLeft(2, '0')}';
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day).difference(today).inDays;
    if (day == 0) return "aujourd'hui à $time";
    if (day == 1) return 'demain à $time';
    return '${names[d.weekday - 1]} à $time';
  }
}

class AlarmPage extends StatelessWidget {
  const AlarmPage({super.key});

  static const _days = [(1, 'L'), (2, 'M'), (3, 'M'), (4, 'J'), (5, 'V'), (6, 'S'), (7, 'D')];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Réveil')),
      body: ListenableBuilder(
        listenable: Listenable.merge([alarm, stations]),
        builder: (context, _) => ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
          SwitchListTile(
            title: const Text('Réveil en musique', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: alarm.nextText == null ? null : Text('Prochain réveil ${alarm.nextText}'),
            value: alarm.enabled,
            onChanged: (v) => alarm.update((a) => a.enabled = v),
          ),
          Center(
            child: TextButton(
              onPressed: () async {
                final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: alarm.hour, minute: alarm.minute));
                if (t != null) {
                  alarm.update((a) {
                    a.hour = t.hour;
                    a.minute = t.minute;
                  });
                }
              },
              child: Text('${alarm.hour}:${alarm.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w300)),
            ),
          ),
          const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text('Répéter')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              for (final (d, letter) in _days)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => alarm.update((a) => a.days.contains(d) ? a.days.remove(d) : a.days.add(d)),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Container(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle, color: alarm.days.contains(d) ? scheme.primary : scheme.surfaceContainerHighest),
                          alignment: Alignment.center,
                          child: Text(letter,
                              style: TextStyle(fontWeight: FontWeight.bold, color: alarm.days.contains(d) ? scheme.onPrimary : null)),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          if (alarm.days.isEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text('Aucun jour choisi : le réveil sonnera une seule fois.')),
          const SizedBox(height: 12),
          ListTile(
            title: const Text('Radio'),
            trailing: DropdownButton<String>(
              value: alarm.station?.url,
              items: [
                for (final s in [...stations.favoriteStations, ...stations.list.where((x) => !stations.isFavorite(x))])
                  DropdownMenuItem(value: s.url, child: Text(s.cleanTitle, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (u) => alarm.update((a) => a.stationUrl = u),
            ),
          ),
          SwitchListTile(
            title: const Text('Volume progressif'),
            value: alarm.gradual,
            onChanged: (v) => alarm.update((a) => a.gradual = v),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              "Laisse Player ouvert (ou en arrière‑plan) pour qu'il puisse sonner, et branche ton appareil la nuit. "
              'Le volume du réveil suit celui de ton appareil : vérifie‑le avant de dormir.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        ]),
      ),
    );
  }
}
