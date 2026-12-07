// Window on Windows and Linux (window_manager): Windows 11 title bar drawn by Player,
// and the mini player, a small window that stays above the others, as on Mac.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'audio_quality.dart';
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

  bool mini = false;
  bool _ready = false;
  Rect? _saved;

  bool get onTop => prefs.getBool('mini-on-top') ?? true;

  Future<void> init() async {
    if (!supported) return;
    try {
      await windowManager.ensureInitialized();
      await windowManager.setMinimumSize(const Size(380, 520));
      if (customTitleBar) await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
      _ready = true;
    } catch (_) {
      // Window control unavailable: Player works as before, without the mini player.
    }
  }

  bool get available => supported && _ready;

  Future<void> toggleMini() => mini ? exitMini() : enterMini();

  Future<void> enterMini() async {
    if (!available || mini) return;
    _saved = await windowManager.getBounds();
    if (await windowManager.isMaximized()) await windowManager.unmaximize();
    if (await windowManager.isFullScreen()) await windowManager.setFullScreen(false);
    mini = true;
    notifyListeners();
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
    await windowManager.setMinimumSize(miniSize);
    await windowManager.setSize(miniSize);
    await windowManager.setResizable(false);
    await windowManager.setAlwaysOnTop(onTop);
    // Bottom right of the screen, where it bothers the least, the first time; then where it was left.
    final x = prefs.getDouble('mini-x'), y = prefs.getDouble('mini-y');
    if (x != null && y != null) {
      await windowManager.setPosition(Offset(x, y));
    } else {
      await windowManager.setAlignment(Alignment.bottomRight);
    }
  }

  Future<void> exitMini() async {
    if (!mini) return;
    final pos = await windowManager.getPosition();
    prefs.setDouble('mini-x', pos.dx);
    prefs.setDouble('mini-y', pos.dy);
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setResizable(true);
    await windowManager.setMinimumSize(const Size(380, 520));
    if (!customTitleBar) await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    final r = _saved;
    if (r != null) await windowManager.setBounds(r);
    mini = false;
    notifyListeners();
  }

  Future<void> setOnTop(bool v) async {
    await prefs.setBool('mini-on-top', v);
    if (mini) await windowManager.setAlwaysOnTop(v);
    notifyListeners();
  }
}

/// Windows 11 title bar: app name, drag to move, double click to maximize, and the system buttons.
class PlayerTitleBar extends StatelessWidget {
  const PlayerTitleBar({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 34,
      child: WindowCaption(
        brightness: Theme.of(context).brightness,
        backgroundColor: scheme.surfaceContainerHigh,
        title: Row(children: [
          Image.asset('assets/icon-rounded.png', width: 16, height: 16, errorBuilder: (_, __, ___) => const SizedBox(width: 16)),
          const SizedBox(width: 10),
          Text('Player', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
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
            final top = player.tint?.$1 ?? const Color(0xFF2A2A3A);
            final bottom = player.tint?.$2 ?? const Color(0xFF15151F);
            const white = Colors.white;
            final episode = c?.kind == MediaKind.episode;
            final q = audioQuality.current;
            return Theme(
              data: ThemeData(brightness: Brightness.dark, colorSchemeSeed: themeSettings.accent, useMaterial3: true),
              child: Material(
                child: DragToMoveArea(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 500),
                    decoration: BoxDecoration(gradient: LinearGradient(colors: [top, bottom])),
                    child: Row(children: [
                      Art(url: player.coverUrl, label: c?.title ?? 'Player', size: DesktopWindow.miniSize.height, radius: 0),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c == null ? 'Player' : (t?.title ?? c.title),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: white, fontWeight: FontWeight.w700, fontSize: 14)),
                          Text(
                              c == null
                                  ? tr.chooseSomething
                                  : player.error ?? (player.isLoading ? tr.connecting : (t != null ? '${t.artist} · ${c.title}' : (player.program ?? c.subtitle))),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          if (q != null && !q.isEmpty)
                            Text(q.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w600)),
                          Row(children: [
                            _btn(episode ? Icons.replay : Icons.skip_previous_rounded, episode ? tr.back15 : tr.previous,
                                c == null ? null : () => episode ? player.skip(-15) : player.previous()),
                            player.isLoading
                                ? const Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: white)))
                                : _btn(player.isPlaying ? (player.isLive ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded,
                                    player.isPlaying ? tr.pause : tr.listen, c == null ? null : player.toggle, size: 30),
                            _btn(episode ? Icons.forward_30 : Icons.skip_next_rounded, episode ? tr.forward30 : tr.next,
                                c == null ? null : () => episode ? player.skip(30) : player.next()),
                          ]),
                        ]),
                      ),
                      Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                        _btn(desktopWindow.onTop ? Icons.push_pin : Icons.push_pin_outlined, tr.alwaysOnTop,
                            () => desktopWindow.setOnTop(!desktopWindow.onTop), selected: desktopWindow.onTop),
                        _btn(Icons.open_in_full_rounded, tr.backToBigWindow, desktopWindow.exitMini),
                      ]),
                      const SizedBox(width: 4),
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
        visualDensity: VisualDensity.compact,
        iconSize: size,
        color: selected ? Colors.white : Colors.white70,
        disabledColor: Colors.white24,
        icon: Icon(icon),
        onPressed: onTap,
      );
}
