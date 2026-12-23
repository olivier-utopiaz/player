// Player for Android, Windows and Linux: radio stations, albums and podcasts.
// Free software under the GNU GPL v3 license, created by Olivier with Claude (Anthropic).

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'alarm.dart';
import 'audio_quality.dart';
import 'design.dart';
import 'desktop_window.dart';
import 'equalizer.dart';
import 'folders.dart';
import 'history.dart';
import 'l10n/l10n.dart';
import 'mpv_audio.dart';
import 'nextcloud.dart';
import 'notify.dart';
import 'offline.dart';
import 'play_store.dart';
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
      androidNotificationIcon: 'drawable/ic_notification',
    );
  }
  await initStorage();
  // Windows and Linux: Windows 11 title bar and mini player.
  await desktopWindow.init();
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
  if (hasRecording) recorder.load();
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
  // Ctrl+Shift+M: mini player, and back.
  if (ctrl && HardwareKeyboard.instance.isShiftPressed && e.logicalKey == LogicalKeyboardKey.keyM && e is KeyDownEvent && desktopWindow.available) {
    desktopWindow.toggleMini();
    return true;
  }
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

  /// Shared theme, light or dark (following the system or the choice made in Themes): cool neutral
  /// surfaces, the theme's color as an accent, hairline edges instead of shadows, fade transitions on desktop.
  static ThemeData _theme(Brightness b, Color accent) {
    final scheme = PlayerDesign.scheme(b, accent);
    // Windows 11: its font (Segoe UI Variable) and its smaller roundings on buttons and fields.
    final win = Platform.isWindows;
    final r = PlayerDesign.radius;
    final small = PlayerDesign.smallRadius;
    final controlShape = WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(win ? 4 : 10)));
    final hairline = BorderSide(color: scheme.outlineVariant);
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: win ? 'Segoe UI Variable Text' : null,
      fontFamilyFallback: win ? const ['Segoe UI'] : null,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(style: ButtonStyle(shape: controlShape, elevation: const WidgetStatePropertyAll(0))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: ButtonStyle(shape: controlShape, side: WidgetStatePropertyAll(BorderSide(color: scheme.outline.withValues(alpha: 0.6))))),
      textButtonTheme: TextButtonThemeData(style: ButtonStyle(shape: controlShape)),
      elevatedButtonTheme: ElevatedButtonThemeData(style: ButtonStyle(shape: controlShape, elevation: const WidgetStatePropertyAll(0))),
      segmentedButtonTheme: SegmentedButtonThemeData(style: ButtonStyle(side: WidgetStatePropertyAll(BorderSide(color: scheme.outline.withValues(alpha: 0.5))))),
      chipTheme: ChipThemeData(
        side: hairline,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(win ? 4 : 8)),
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
      ),
      searchBarTheme: SearchBarThemeData(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(win ? 4 : 24))),
        side: WidgetStatePropertyAll(hairline),
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
        elevation: const WidgetStatePropertyAll(0),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(small)), borderSide: BorderSide(color: scheme.outline.withValues(alpha: 0.6))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(small)), borderSide: BorderSide(color: scheme.outline.withValues(alpha: 0.6))),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: hairline)),
          backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainer),
          elevation: const WidgetStatePropertyAll(6),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainer,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: hairline),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(win ? 8 : 20), side: hairline),
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: scheme.surfaceContainerLow, surfaceTintColor: Colors.transparent),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r))),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        textStyle: TextStyle(color: scheme.onSurface, fontSize: 12),
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(small), border: Border.fromBorderSide(hairline)),
      ),
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(color: scheme.onSurface, fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.2),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r)),
        selectedTileColor: scheme.onSurface.withValues(alpha: 0.06),
        selectedColor: scheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: hairline),
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorColor: scheme.onSurface.withValues(alpha: 0.08),
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r)),
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: PlayerDesign.window(b),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: scheme.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant)),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.14),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7, elevation: 0, pressedElevation: 0),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(linearTrackColor: scheme.onSurface.withValues(alpha: 0.10)),
      switchTheme: SwitchThemeData(trackOutlineColor: WidgetStatePropertyAll(scheme.outline.withValues(alpha: 0.5))),
      scrollbarTheme: const ScrollbarThemeData(radius: Radius.circular(8), thickness: WidgetStatePropertyAll(4)),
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
        theme: _theme(Brightness.light, themeSettings.accentFor(Brightness.light)),
        darkTheme: _theme(Brightness.dark, themeSettings.accentFor(Brightness.dark)),
        themeMode: themeSettings.mode,
        locale: appLocale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Home(key: ValueKey(appLocale)),
        // Windows and Linux: the mini player replaces the window's content (the app stays as it was
        // underneath); Windows: title bar drawn by Player above every screen.
        builder: (context, child) => ListenableBuilder(
          listenable: desktopWindow,
          builder: (context, _) {
            final main = DesktopWindow.customTitleBar && desktopWindow.available
                ? Column(children: [const PlayerTitleBar(), Expanded(child: child!)])
                : child!;
            if (!desktopWindow.available) return main;
            return IndexedStack(index: desktopWindow.mini ? 1 : 0, children: [
              main,
              if (desktopWindow.mini) Overlay(initialEntries: [OverlayEntry(builder: (_) => const MiniWindow())]) else const SizedBox.shrink(),
            ]);
          },
        ),
      ),
    );
  }
}
