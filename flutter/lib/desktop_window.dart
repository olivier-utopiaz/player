// Window on Windows and Linux (window_manager): Windows 11 title bar drawn by Player,
// and the mini player, a small window that stays above the others, as on Mac.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' as acrylic;
import 'package:window_manager/window_manager.dart';

import 'audio_quality.dart';
import 'design.dart';
import 'l10n/l10n.dart';
import 'player.dart';
import 'stores.dart';
import 'themes.dart';
import 'ui.dart';

final desktopWindow = DesktopWindow();

class DesktopWindow extends ChangeNotifier {
  static bool get supported => Platform.isWindows || Platform.isLinux;

  /// Windows: the title bar is drawn by Player, in the colors of the app (Windows 11 look).
  static bool get customTitleBar => Platform.isWindows;

  static const miniSize = Size(420, 112);
  static const _minSize = Size(380, 520);

  /// Linux: size of the window, set by Player itself (linux/runner/my_application.cc).
  static const _linuxWindow = MethodChannel('net.utopiaz.player/window');

  bool mini = false;
  bool _ready = false;
  Rect? _saved;

  bool get onTop => prefs.getBool('mini-on-top') ?? true;

  /// Windows: the window's material (Mica on Windows 11, acrylic on Windows 10) shows behind the
  /// sidebar and the title bar. False elsewhere, or when it could not be set: plain colors then.
  bool translucent = false;
  bool _acrylicReady = false;
  Brightness? _backdropFor;

  /// The user can turn the effect off in the Settings (Windows).
  bool get effectWanted => prefs.getBool('window-effect') ?? true;

  /// Windows 11 starts at build 22000; Mica needs it, Windows 10 gets acrylic.
  static bool get _windows11 {
    final m = RegExp(r'Build (\d+)').firstMatch(Platform.operatingSystemVersion);
    return (int.tryParse(m?.group(1) ?? '') ?? 0) >= 22000;
  }

  /// Sets (or removes) the window's material, in light or dark. Called again when the brightness changes.
  Future<void> applyBackdrop(Brightness b) async {
    if (!Platform.isWindows || !_ready || _backdropFor == b) return;
    _backdropFor = b;
    final dark = b == Brightness.dark;
    try {
      if (!_acrylicReady) {
        await acrylic.Window.initialize();
        _acrylicReady = true;
      }
      if (!effectWanted) {
        await acrylic.Window.setEffect(effect: acrylic.WindowEffect.disabled, dark: dark);
        _setTranslucent(false);
        return;
      }
      if (_windows11) {
        await acrylic.Window.setEffect(effect: acrylic.WindowEffect.mica, dark: dark);
      } else {
        // Windows 10: acrylic tinted with Player's neutrals, dense enough to stay readable.
        await acrylic.Window.setEffect(effect: acrylic.WindowEffect.acrylic, color: PlayerDesign.window(b).withValues(alpha: 0.8), dark: dark);
      }
      _setTranslucent(true);
    } catch (_) {
      // Effect unavailable (old Windows, remote session): the plain colors stay.
      _setTranslucent(false);
    }
  }

  void _setTranslucent(bool v) {
    if (translucent == v) return;
    translucent = v;
    notifyListeners();
  }

  Future<void> setEffectWanted(bool v) async {
    await prefs.setBool('window-effect', v);
    final b = _backdropFor;
    _backdropFor = null;
    if (b != null) await applyBackdrop(b);
    notifyListeners();
  }

  Future<void> init() async {
    if (!supported) return;
    try {
      await windowManager.ensureInitialized();
      if (Platform.isLinux) {
        await _linuxSize(min: _minSize);
      } else {
        await windowManager.setMinimumSize(_minSize);
      }
      if (customTitleBar) await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
      _ready = true;
    } catch (_) {
      // Window control unavailable: Player works as before, without the mini player.
    }
  }

  bool get available => supported && _ready;

  /// Linux: minimum size and, if given, new size of the window; [locked] = the user cannot resize it.
  /// Not done with window_manager: on GNOME its resize could be lost while the title bar was being
  /// hidden (the mini player stayed as big as the window), and its limits counted the window's shadow.
  Future<void> _linuxSize({required Size min, Size? size, bool locked = false}) => _linuxWindow.invokeMethod('setSize', {
        'minWidth': min.width.round(),
        'minHeight': min.height.round(),
        if (size != null) 'width': size.width.round(),
        if (size != null) 'height': size.height.round(),
        'locked': locked,
      });

  /// Linux: waits (one second at most) for the window manager to give the window the size asked for.
  Future<void> _linuxSettled(bool Function(Size) reached) async {
    for (var i = 0; i < 20 && !reached(await windowManager.getSize()); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Opening and leaving the mini player take several steps: one at a time, in the order asked for.
  Future<void> _lastChange = Future.value();
  Future<void> _inTurn(Future<void> Function() change) {
    final done = _lastChange.then((_) => change());
    _lastChange = done.catchError((_) {});
    return done;
  }

  Future<void> toggleMini() => _inTurn(() => mini ? _exitMini() : _enterMini());
  Future<void> enterMini() => _inTurn(_enterMini);
  Future<void> exitMini() => _inTurn(_exitMini);

  Future<void> _enterMini() async {
    if (!available || mini) return;
    _saved = await windowManager.getBounds();
    if (await windowManager.isMaximized()) await windowManager.unmaximize();
    if (await windowManager.isFullScreen()) await windowManager.setFullScreen(false);
    mini = true;
    notifyListeners();
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
    if (Platform.isLinux) {
      await _linuxSize(min: miniSize, size: miniSize, locked: true);
      // Moved while still big, the window would be kept inside the screen, far from its place.
      await _linuxSettled((s) => s == miniSize);
    } else {
      await windowManager.setMinimumSize(miniSize);
      await windowManager.setSize(miniSize);
      await windowManager.setResizable(false);
    }
    await windowManager.setAlwaysOnTop(onTop);
    // Bottom right of the screen, where it bothers the least, the first time; then where it was left.
    final x = prefs.getDouble('mini-x'), y = prefs.getDouble('mini-y');
    if (x != null && y != null) {
      await windowManager.setPosition(Offset(x, y));
    } else {
      await windowManager.setAlignment(Alignment.bottomRight);
    }
  }

  Future<void> _exitMini() async {
    if (!mini) return;
    final pos = await windowManager.getPosition();
    prefs.setDouble('mini-x', pos.dx);
    prefs.setDouble('mini-y', pos.dy);
    await windowManager.setAlwaysOnTop(false);
    final r = _saved;
    if (Platform.isLinux) {
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      if (r != null) await windowManager.setPosition(r.topLeft);
      await _linuxSize(min: miniSize, size: r?.size ?? _minSize);
    } else {
      await windowManager.setResizable(true);
      await windowManager.setMinimumSize(_minSize);
      if (r != null) await windowManager.setBounds(r);
    }
    mini = false;
    notifyListeners();
    if (Platform.isLinux) {
      // The big window's minimum comes back once the window has grown: before that, GTK would take
      // the mini player's size, now too small, for the size to correct and stop at the minimum.
      await _linuxSettled((s) => s.width >= _minSize.width && s.height >= _minSize.height);
      await _linuxSize(min: _minSize);
    }
  }

  Future<void> setOnTop(bool v) async {
    await prefs.setBool('mini-on-top', v);
    if (mini) await windowManager.setAlwaysOnTop(v);
    notifyListeners();
  }
}

/// Windows 11 title bar: app name, drag to move, double click to maximize, the mini player button
/// and the system buttons. Transparent over Mica, so the window's material shows through.
class PlayerTitleBar extends StatelessWidget {
  const PlayerTitleBar({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 34,
      child: WindowCaption(
        brightness: Theme.of(context).brightness,
        backgroundColor: PlayerDesign.windowFill(Theme.of(context).brightness, translucent: desktopWindow.translucent),
        title: Row(children: [
          Image.asset('assets/icon-rounded.png', width: 16, height: 16, errorBuilder: (_, __, ___) => const SizedBox(width: 16)),
          const SizedBox(width: 10),
          Text('Player', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const Spacer(),
          // Mini player, always visible next to the window buttons.
          IconButton(
            tooltip: tr.miniPlayerShortcut,
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            color: scheme.onSurfaceVariant,
            icon: const Icon(Icons.picture_in_picture_alt_rounded),
            onPressed: desktopWindow.enterMini,
          ),
        ]),
      ),
    );
  }
}

/// The mini player: artwork, title, quality, playback buttons, always-on-top pin and return to the big window.
class MiniWindow extends StatelessWidget {
  const MiniWindow({super.key});

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): desktopWindow.exitMini,
        const SingleActivator(LogicalKeyboardKey.space): player.toggle,
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
          listenable: Listenable.merge([player, desktopWindow, audioQuality]),
          builder: (context, _) {
            final c = player.current;
            final t = player.track;
            final top = player.tint?.$1 ?? const Color(0xFF1F2333);
            final bottom = player.tint?.$2 ?? const Color(0xFF0B0D14);
            const white = Colors.white;
            final episode = c?.kind == MediaKind.episode;
            final q = audioQuality.current;
            return Theme(
              data: ThemeData(colorScheme: PlayerDesign.scheme(Brightness.dark, themeSettings.accentFor(Brightness.dark)), useMaterial3: true),
              child: Material(
                child: DragToMoveArea(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 500),
                    // Frameless window: plain background in the artwork's dark tone (a gradient left a light
                    // band beside the artwork), and a hairline edge that keeps it neat over any background.
                    decoration: BoxDecoration(
                      color: Color.lerp(top, bottom, 0.7),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                    ),
                    child: Row(children: [
                      // Artwork inset with rounded corners, as in the app's playback bar.
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Art(url: player.coverUrl, label: c?.title ?? 'Player', size: DesktopWindow.miniSize.height - 24, radius: PlayerDesign.smallRadius + 2),
                      ),
                      // Title and subtitle at the top of the artwork, buttons and quality on its bottom line.
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(c == null ? 'Player' : (t?.title ?? c.title),
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: white, fontWeight: FontWeight.w700, fontSize: 14, height: 1.2)),
                              const SizedBox(height: 2),
                              Text(
                                  c == null
                                      ? tr.chooseSomething
                                      : player.error ?? (player.isLoading ? tr.connecting : (t != null ? '${t.artist} · ${c.title}' : (player.program ?? c.subtitle))),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.2)),
                            ]),
                            SizedBox(
                              height: 34,
                              child: Row(children: [
                                _btn(episode ? Icons.replay : Icons.skip_previous_rounded, episode ? tr.back15 : tr.previous,
                                    c == null ? null : () => episode ? player.skip(-15) : player.previous()),
                                player.isLoading
                                    ? const Padding(
                                        padding: EdgeInsets.symmetric(horizontal: 11),
                                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: white)))
                                    : Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 4),
                                        child: IconButton.filled(
                                          tooltip: player.isPlaying ? tr.pause : tr.listen,
                                          iconSize: 22,
                                          // No inner padding: the icon sits exactly in the middle of the circle.
                                          padding: EdgeInsets.zero,
                                          style: IconButton.styleFrom(fixedSize: const Size(34, 34), minimumSize: const Size(34, 34)),
                                          icon: Icon(player.isPlaying ? (player.isLive ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded),
                                          onPressed: c == null ? null : player.toggle,
                                        ),
                                      ),
                                _btn(episode ? Icons.forward_30 : Icons.skip_next_rounded, episode ? tr.forward30 : tr.next,
                                    c == null ? null : () => episode ? player.skip(30) : player.next()),
                                const SizedBox(width: 8),
                                // Stream quality, as a small badge (shown once it is known).
                                if (q != null && !q.isEmpty)
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                                      ),
                                      child: Text(q.label,
                                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w600)),
                                    ),
                                  ),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                      // Pin and return to the big window: on the artwork's top and bottom lines too.
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          _btn(desktopWindow.onTop ? Icons.push_pin : Icons.push_pin_outlined, tr.alwaysOnTop,
                              () => desktopWindow.setOnTop(!desktopWindow.onTop), size: 18, selected: desktopWindow.onTop),
                          _btn(Icons.open_in_full_rounded, tr.backToBigWindow, desktopWindow.exitMini, size: 18),
                        ]),
                      ),
                      const SizedBox(width: 8),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  static Widget _btn(IconData icon, String tooltip, VoidCallback? onTap, {double size = 22, bool selected = false}) => IconButton(
        tooltip: tooltip,
        // 34 px square: the row of buttons lines up with the artwork's bottom edge.
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 34, height: 34),
        iconSize: size,
        color: selected ? Colors.white : Colors.white70,
        disabledColor: Colors.white24,
        icon: Icon(icon),
        onPressed: onTap,
      );
}
