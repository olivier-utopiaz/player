// Player pour Android, Windows et Linux : radios, albums et podcasts.
// Logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic).

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'alarm.dart';
import 'folders.dart';
import 'history.dart';
import 'nextcloud.dart';
import 'notify.dart';
import 'offline.dart';
import 'player.dart';
import 'recorder.dart';
import 'stats.dart';
import 'stores.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Linux : la lecture passe par mpv (media_kit). Windows garde son moteur actuel.
  if (Platform.isLinux) JustAudioMediaKit.ensureInitialized(linux: true, windows: false);
  if (Platform.isAndroid) {
    // Lecture en arrière-plan, notification et écran verrouillé.
    await JustAudioBackground.init(
      androidNotificationChannelId: 'net.utopiaz.player.audio',
      androidNotificationChannelName: 'Lecture',
      androidNotificationOngoing: true,
    );
  }
  await initStorage();
  await stations.load();
  await nextcloud.load();
  folders.load();
  downloads.load();
  alarm.load();
  history.load();
  listening.load();
  recorder.load();
  player.restoreLastStation();
  notifier.onOpen = _open;
  await notifier.init();
  runApp(const PlayerApp());
  await podcasts.load();
  // Nouveaux épisodes : vérifiés toutes les deux heures tant que Player est ouvert.
  Timer.periodic(const Duration(hours: 2), (_) => podcasts.refresh());
}

/// On a touché une alerte : on lance la radio ou l'épisode concerné.
void _open(String payload) {
  final parts = payload.split('|');
  if (parts.first == 'radio' && parts.length > 1) {
    final s = stations.list.where((x) => x.url == parts[1]).firstOrNull;
    if (s != null) player.playStation(s);
  } else if (parts.first == 'episode' && parts.length > 2) {
    final e = podcasts.find(parts[1])?.episodes.where((x) => x.audioUrl == parts[2]).firstOrNull;
    if (e != null) player.playEpisode(e);
  }
}

class PlayerApp extends StatelessWidget {
  const PlayerApp({super.key});

  static const accent = Color(0xFFD61A3C);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: accent, useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: accent, brightness: Brightness.dark, useMaterial3: true),
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Home(),
    );
  }
}
