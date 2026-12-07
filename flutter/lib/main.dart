// Player for Android, Windows and Linux: radio stations, albums and podcasts.
// Free software under the GNU GPL v3 license, created by Olivier with Claude (Anthropic).

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'alarm.dart';
import 'audio_quality.dart';
import 'equalizer.dart';
import 'folders.dart';
import 'history.dart';
import 'l10n/l10n.dart';
import 'mpv_audio.dart';
import 'nextcloud.dart';
import 'notify.dart';
import 'offline.dart';
import 'player.dart';
import 'recorder.dart';
import 'stats.dart';
import 'stores.dart';
import 'subsonic.dart';
import 'themes.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage();
  // Linux and Windows: playback goes through mpv (media_kit), with the equalizer.
  if (Platform.isLinux || Platform.isWindows) MpvAudio.ensureInitialized();
  if (Platform.isAndroid) {
    // Background playback, notification and lock screen.
    await JustAudioBackground.init(
      androidNotificationChannelId: 'net.utopiaz.player.audio',
      androidNotificationChannelName: tr.playback,
      androidNotificationOngoing: true,
    );
  }
  await initStorage();
  themeSettings.load();
  await installDefaultSelection();
  // Equalizer settings restored at launch (Linux, Windows: before the player is created).
  unawaited(equalizer.apply());
  await stations.load();
  await nextcloud.load();
  // Bandcamp or Subsonic server: connects in the background, without delaying startup.
  unawaited(subsonic.load());
  folders.load();
  downloads.load();
  alarm.load();
  history.load();
  listening.load();
  recorder.load();
  player.restoreLastStation();
  // Sound quality of what is playing (full player, albums).
  audioQuality.current;
  notifier.onOpen = _open;
  await notifier.init();
  HardwareKeyboard.instance.addHandler(_shortcuts);
  runApp(const PlayerApp());
  await podcasts.load();
  // New episodes: checked every two hours as long as Player is open.
  Timer.periodic(const Duration(hours: 2), (_) => podcasts.refresh());
}

/// Desktop shortcuts: Space = play/pause, Ctrl+↑/↓ = volume.
/// Nothing happens while typing in a text field.
bool _shortcuts(KeyEvent e) {
  if (e is! KeyDownEvent && e is! KeyRepeatEvent) return false;
  if (!(Platform.isLinux || Platform.isWindows)) return false;
  final focus = FocusManager.instance.primaryFocus?.context;
  if (focus != null && (focus.widget is EditableText || focus.findAncestorWidgetOfExactType<EditableText>() != null)) return false;
  final ctrl = HardwareKeyboard.instance.isControlPressed;
  if (e.logicalKey == LogicalKeyboardKey.space && e is KeyDownEvent && !ctrl) {
    if (player.current == null) return false;
    player.toggle();
    return true;
  }
  if (ctrl && e.logicalKey == LogicalKeyboardKey.arrowUp) {
    player.setVolume((player.volume + 0.1).clamp(0.0, 1.0));
    return true;
  }
  if (ctrl && e.logicalKey == LogicalKeyboardKey.arrowDown) {
    player.setVolume((player.volume - 0.1).clamp(0.0, 1.0));
    return true;
  }
  return false;
}

/// An alert was tapped: we start the station or episode concerned.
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

  /// Shared theme, light or dark (following the system or the choice made in Themes), in the color
  /// of the chosen theme: rounded corners, subtle bars, fade transitions on desktop.
  static ThemeData _theme(Brightness b, Color accent) {
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: b);
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(backgroundColor: scheme.surface, scrolledUnderElevation: 0, centerTitle: false),
      listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
        selectedLabelTextStyle: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
      ),
      sliderTheme: const SliderThemeData(trackHeight: 4, thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7)),
      scrollbarTheme: const ScrollbarThemeData(radius: Radius.circular(8), thickness: WidgetStatePropertyAll(6)),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Language chosen in the Settings: everything rebuilds in the new language, without restarting.
    return ListenableBuilder(
      listenable: Listenable.merge([appLanguage, themeSettings]),
      builder: (context, child) => MaterialApp(
        title: 'Player',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light, themeSettings.accent),
        darkTheme: _theme(Brightness.dark, themeSettings.accent),
        themeMode: themeSettings.mode,
        locale: appLocale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Home(key: ValueKey(appLocale)),
      ),
    );
  }
}
