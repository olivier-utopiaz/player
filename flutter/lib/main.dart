// Player pour Android et Windows : radios et podcasts.
// Logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'alarm.dart';
import 'folders.dart';
import 'player.dart';
import 'stores.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  folders.load();
  alarm.load();
  player.restoreLastStation();
  runApp(const PlayerApp());
  podcasts.load();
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
