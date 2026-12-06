// Alertes du système : un artiste suivi passe à la radio, un nouvel épisode est sorti,
// un enregistrement programmé commence. Sur Android, Windows et Linux.

import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'l10n/l10n.dart';

final notifier = Notifier();

class Notifier {
  final _n = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _id = 1;

  /// Appelé quand on touche une alerte : la charge utile dit quoi lancer.
  void Function(String payload)? onOpen;

  Future<void> init() async {
    if (_ready || !(Platform.isAndroid || Platform.isWindows || Platform.isLinux)) return;
    try {
      await _n.initialize(
        InitializationSettings(
          android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
          windows: const WindowsInitializationSettings(
            appName: 'Player',
            appUserModelId: 'Utopiaz.Player',
            guid: '7d3a0a8e-5c55-4b8e-9a51-3e2f0d6b9c41',
          ),
          linux: LinuxInitializationSettings(defaultActionName: tr.open),
        ),
        onDidReceiveNotificationResponse: (r) {
          final p = r.payload;
          if (p != null && p.isNotEmpty) onOpen?.call(p);
        },
      );
      _ready = true;
    } catch (_) {}
  }

  /// Android 13 et plus demande l'autorisation d'afficher des alertes.
  Future<void> ask() async {
    if (!Platform.isAndroid) return;
    try {
      await _n.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    } catch (_) {}
  }

  Future<void> show(String title, String body, {String? payload}) async {
    await init();
    if (!_ready) return;
    try {
      await _n.show(
        _id++,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails('player-alertes', tr.alertsChannel,
              channelDescription: tr.alertsChannelHelp, importance: Importance.high, priority: Priority.high),
          windows: const WindowsNotificationDetails(),
          linux: const LinuxNotificationDetails(),
        ),
        payload: payload,
      );
    } catch (_) {}
  }
}
