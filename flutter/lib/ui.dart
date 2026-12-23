// Shared interface: navigation, mini player, settings, small components.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'albums_page.dart';
import 'alarm.dart';
import 'design.dart';
import 'desktop_window.dart';
import 'equalizer.dart';
import 'for_you.dart';
import 'l10n/l10n.dart';
import 'lyrics.dart';
import 'music_sources.dart';
import 'now_playing.dart';
import 'offline.dart';
import 'play_store.dart';
import 'player.dart';
import 'podcasts_page.dart';
import 'radios_page.dart';
import 'stats.dart';
import 'stores.dart';
import 'subsonic.dart';
import 'themes.dart';
import 'version.dart';
import 'welcome.dart';

// MARK: Small helpers

Color tintFor(String name) {
  const palette = [Colors.pink, Colors.orange, Colors.purple, Colors.indigo, Colors.teal, Colors.red, Colors.blue, Colors.green];
  var n = 0;
  for (final c in name.codeUnits) {
    n = (n * 31 + c) & 0xFFFF;
  }
  return palette[n % palette.length];
}

void snack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

Future<List<String>> pickFiles() async {
  final files = await FilePicker.pickFiles();
  return files.map((f) => f.path).whereType<String>().toList();
}

Future<void> openLink(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

final githubUrl = Uri.parse('https://github.com/olivier-utopiaz/player');
final issuesUrl = Uri.parse('https://github.com/olivier-utopiaz/player/issues');
final discordUrl = Uri.parse('https://discord.gg/ZUdKePDbz9');
final kofiUrl = Uri.parse('https://ko-fi.com/utopiazlelab');

/// Cover or logo (web URL or file), otherwise initials on a gradient.
class Art extends StatelessWidget {
  const Art({super.key, this.url, required this.label, this.size = 48, this.radius = 10, this.icon});

  final String? url;
  final String label;
  final double size;
  final double radius;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tint = tintFor(label);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(gradient: LinearGradient(colors: [tint, tint.withValues(alpha: 0.6)])),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, color: Colors.white, size: size * 0.4)
          : Text(initials(label), style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: size * 0.32)),
    );
    final provider = imageFor(url);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: provider == null
            ? fallback
            : Image(image: provider, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => fallback),
      ),
    );
  }

  static String initials(String s) {
    final words = s.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).take(2);
    return words.map((w) => w.substring(0, 1)).join().toUpperCase();
  }
}

/// One action of a context menu (right click on desktop, long press on a phone).
typedef MenuAction = (IconData icon, String label, VoidCallback onTap);

/// Context menu: next to the pointer for a right click, as a bottom sheet for a long press.
void showActions(BuildContext context, List<MenuAction> actions, {Offset? at}) {
  if (at != null) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        for (final a in actions)
          PopupMenuItem(value: a.$3, child: Row(children: [Icon(a.$1, size: 20), const SizedBox(width: 12), Text(a.$2)])),
      ],
    ).then((f) => f?.call());
    return;
  }
  showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final a in actions)
          ListTile(
            leading: Icon(a.$1),
            title: Text(a.$2),
            onTap: () {
              Navigator.pop(sheet);
              a.$3();
            },
          ),
      ]),
    ),
  );
}

/// A cover that can be changed: an edit button shows up when the pointer is over it (desktop),
/// right click opens the menu, long press too (phone).
class EditableArt extends StatefulWidget {
  const EditableArt({super.key, required this.child, required this.tooltip, required this.onEdit, this.actions = const [], this.contextMenu = true});
  final Widget child;

  /// false when the tile around it already has its own right-click and long-press menu.
  final bool contextMenu;
  final String tooltip;
  final VoidCallback onEdit;

  /// Other actions of the right-click menu, after "Change the cover".
  final List<MenuAction> actions;

  @override
  State<EditableArt> createState() => _EditableArtState();
}

class _EditableArtState extends State<EditableArt> {
  bool _hover = false;

  List<MenuAction> get _all => [(Icons.image_search, widget.tooltip, widget.onEdit), ...widget.actions];

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onSecondaryTapUp: widget.contextMenu ? (d) => showActions(context, _all, at: d.globalPosition) : null,
        onLongPress: widget.contextMenu ? () => showActions(context, _all) : null,
        child: Stack(children: [
          widget.child,
          Positioned(
            right: 4,
            top: 4,
            child: AnimatedOpacity(
              opacity: _hover ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: IgnorePointer(
                ignoring: !_hover,
                child: Tooltip(
                  message: widget.tooltip,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: widget.onEdit,
                      child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.edit, size: 14, color: Colors.white)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))),
          if (trailing != null) trailing!,
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.text, this.actions = const []});
  final IconData icon;
  final String title, text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 16),
              Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(text, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 20),
              Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
            ]),
          ),
        ),
      );
}

/// Filter chips (genre, topic).
class FilterChips extends StatelessWidget {
  const FilterChips({super.key, required this.values, required this.selected, required this.onSelected});
  final List<String> values;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(label: Text(tr.all), selected: selected == null, onSelected: (_) => onSelected(null)),
          ),
          for (final v in values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(trData(v)), selected: selected == v, onSelected: (_) => onSelected(selected == v ? null : v)),
            ),
        ]),
      );
}

// MARK: Home and navigation

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  /// The last section used: Player reopens on it.
  int _tab = (prefs.getInt('tab') ?? 0).clamp(0, 4);

  void _select(int i) {
    prefs.setInt('tab', i);
    setState(() => _tab = i);
  }

  /// Windows: the window's material was set or removed, the backgrounds change with it.
  void _windowChanged() => setState(() {});

  @override
  void dispose() {
    desktopWindow.removeListener(_windowChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    desktopWindow.addListener(_windowChanged);
    // First launch: the welcome screens, once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (showWelcomeIfNeeded(context)) return;
      // Closed while listening to an episode with the full player open: it opens again on that episode.
      if (player.current?.kind == MediaKind.episode && wasNowPlayingOpen) openNowPlaying(context);
    });
  }

  static List<(IconData, IconData, String)> get _destinations => [
        (Icons.radio_outlined, Icons.radio, tr.radios),
        (Icons.mic_none, Icons.mic, tr.podcasts),
        (Icons.album_outlined, Icons.album, tr.albums),
        (Icons.search, Icons.search, tr.search),
        (Icons.favorite_border, Icons.favorite, tr.forYou),
      ];

  @override
  Widget build(BuildContext context) {
    final pages = const [RadiosPage(), PodcastsPage(), AlbumsPage(), SearchPage(), ForYouPage()];
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 720;
      // Large window: navigation pane with the names beside the icons, as in Windows 11 apps.
      final extended = box.maxWidth >= 1100;
      final body = IndexedStack(index: _tab, children: pages);
      if (wide) {
        // Desktop: sidebar on the window's background, content in a panel with a hairline edge,
        // playback bar across the bottom of the window.
        final scheme = Theme.of(context).colorScheme;
        final radius = Radius.circular(PlayerDesign.radius);
        final brightness = Theme.of(context).brightness;
        // Windows: Mica or acrylic behind the window, in the current brightness.
        if (desktopWindow.available) desktopWindow.applyBackdrop(brightness);
        final translucent = desktopWindow.translucent;
        return Scaffold(
          backgroundColor: PlayerDesign.windowFill(brightness, translucent: translucent),
          body: Row(children: [
            NavigationRail(
              backgroundColor: Colors.transparent,
              selectedIndex: _tab,
              onDestinationSelected: _select,
              labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
              // Wide pane: names at the size of the rest of the text, as in Windows 11 apps.
              selectedLabelTextStyle: extended ? TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600, fontSize: 14) : null,
              unselectedLabelTextStyle: extended ? TextStyle(color: scheme.onSurfaceVariant, fontSize: 14) : null,
              extended: extended,
              minExtendedWidth: 220,
              minWidth: 88,
              groupAlignment: -0.9,
              leading: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 20),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  // The app icon itself, flat: the brand, without a heavy tile and shadow.
                  Image.asset('assets/icon-rounded.png', width: 40, height: 40, filterQuality: FilterQuality.medium,
                      errorBuilder: (_, __, ___) => Icon(Icons.radio_rounded, color: scheme.primary, size: 28)),
                  if (extended) ...[
                    const SizedBox(width: 10),
                    SizedBox(width: 120, child: Text('Player', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2))),
                  ],
                ]),
              ),
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3)),
              ],
              // Equalizer and Settings always within reach, at the bottom of the bar, as on Mac.
              trailingAtBottom: true,
              trailing: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // Mini player always within reach on Windows and Linux, even before anything plays.
                  if (desktopWindow.available)
                    _RailButton(icon: Icons.picture_in_picture_alt_rounded, label: tr.miniPlayer, tooltip: tr.miniPlayerShortcut, extended: extended, onTap: desktopWindow.enterMini),
                  if (Equalizer.supported) _RailButton(icon: Icons.equalizer, label: tr.equalizer, extended: extended, page: () => const EqualizerPage()),
                  _RailButton(icon: Icons.palette_outlined, label: tr.themes, extended: extended, page: () => const ThemesPage()),
                  _RailButton(icon: Icons.settings_outlined, label: tr.settings, extended: extended, page: () => const SettingsPage()),
                ]),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 6, 0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.vertical(top: radius),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1),
                    child: ClipRRect(
                      borderRadius: BorderRadius.vertical(top: radius),
                      child: Material(color: PlayerDesign.panelFill(brightness, translucent: translucent), child: body),
                    ),
                  ),
                ),
              ),
            ),
          ]),
          bottomNavigationBar: const MiniPlayer(floating: true),
        );
      }
      return Scaffold(
        body: body,
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _select,
            destinations: [
              for (final d in _destinations) NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
            ],
          ),
        ]),
      );
    });
  }
}

/// Button at the bottom of the sidebar: icon and name, opens a page.
class _RailButton extends StatelessWidget {
  const _RailButton({required this.icon, required this.label, this.page, this.onTap, this.tooltip, this.extended = false});
  final IconData icon;
  final String label;
  final String? tooltip;

  /// Action instead of a page (mini player).
  final VoidCallback? onTap;

  /// Wide navigation pane: icon and name side by side.
  final bool extended;
  final Widget Function()? page;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final button = Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(PlayerDesign.radius),
        onTap: onTap ?? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page!())),
        child: extended
            ? SizedBox(
                width: 196,
                height: 40,
                child: Row(children: [
                  const SizedBox(width: 16),
                  Icon(icon, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14))),
                ]),
              )
            : SizedBox(
          width: 76,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              Icon(icon, color: scheme.onSurfaceVariant),
              const SizedBox(height: 4),
              Text(label, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// Settings in the top bar, on a phone or a narrow window (on desktop,
/// they are at the bottom of the sidebar).
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= 720) return const SizedBox.shrink();
    return IconButton(
      tooltip: tr.settings,
      icon: const Icon(Icons.settings_outlined),
      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
    );
  }
}

// MARK: Mini player

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, this.floating = false});

  /// On desktop: playback bar across the bottom of the window, with the volume.
  final bool floating;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player, desktopWindow]),
      builder: (context, _) {
        final c = player.current;
        if (c == null) return const SizedBox.shrink();
        final t = player.track;
        final episode = c.kind == MediaKind.episode;
        final scheme = Theme.of(context).colorScheme;
        final card = Material(
          color: floating ? Colors.transparent : scheme.surfaceContainerLow,
          child: InkWell(
            onTap: () => openNowPlaying(context),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (c.kind != MediaKind.radio)
                ListenableBuilder(
                  listenable: Listenable.merge([player.position, player.duration]),
                  builder: (context, _) {
                    final total = player.duration.value?.inMilliseconds ?? 0;
                    return LinearProgressIndicator(
                      minHeight: 2,
                      value: total > 0 ? (player.position.value.inMilliseconds / total).clamp(0.0, 1.0) : 0,
                    );
                  },
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  Art(url: player.coverUrl, label: c.title, size: 44, radius: 8),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(t?.title ?? c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (player.error != null)
                        Text(player.error!, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.error, fontWeight: FontWeight.w600))
                      else
                        Text(player.isLoading ? tr.connecting : (t != null ? '${t.artist} · ${c.title}' : (player.program ?? c.subtitle)),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  if (player.error != null && !player.isLoading)
                    TextButton.icon(
                      onPressed: player.toggle,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(tr.retry),
                    )
                  else if (player.isLoading)
                    const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                  else
                    IconButton(
                      iconSize: floating ? 26 : 32,
                      // Desktop: round play button in the accent, the one strong spot of color in the bar.
                      style: floating ? IconButton.styleFrom(backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary, fixedSize: const Size(40, 40), padding: EdgeInsets.zero) : null,
                      tooltip: player.isPlaying ? tr.pause : tr.listen,
                      icon: Icon(player.isPlaying ? (player.isLive ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded),
                      onPressed: player.toggle,
                    ),
                  IconButton(
                    tooltip: episode ? tr.forward30 : tr.next,
                    icon: Icon(episode ? Icons.forward_30 : Icons.skip_next_rounded),
                    onPressed: () => episode ? player.skip(30) : player.next(),
                  ),
                  if (floating && (Platform.isLinux || Platform.isWindows)) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.volume_down_rounded, size: 20, color: scheme.onSurfaceVariant),
                    SizedBox(
                      width: 130,
                      child: Slider(value: player.volume, onChanged: player.setVolume),
                    ),
                  ],
                  if (floating && desktopWindow.available)
                    IconButton(
                      tooltip: tr.miniPlayerShortcut,
                      icon: const Icon(Icons.picture_in_picture_alt_rounded, size: 20),
                      onPressed: desktopWindow.enterMini,
                    ),
                  if (floating)
                    IconButton(
                      tooltip: tr.fullPlayer,
                      icon: const Icon(Icons.open_in_full_rounded, size: 20),
                      onPressed: () => openNowPlaying(context),
                    ),
                ]),
              ),
            ]),
          ),
        );
        if (!floating) {
          return DecoratedBox(decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant))), child: card);
        }
        return Container(
          decoration: BoxDecoration(
            color: PlayerDesign.windowFill(Theme.of(context).brightness, translucent: desktopWindow.translucent),
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: card,
        );
      },
    );
  }
}

// MARK: Settings

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    // As in Windows 11 settings: titled cards on the window's background, help under each card.
    return Scaffold(
      backgroundColor: PlayerDesign.window(b),
      appBar: AppBar(title: Text(tr.settings), backgroundColor: PlayerDesign.window(b)),
      body: ListenableBuilder(
        listenable: Listenable.merge([alarm, podcasts, downloads, equalizer, subsonic, themeSettings, desktopWindow]),
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
              SettingsGroup(
                title: tr.appearance,
                children: [
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: Text(tr.themes),
                  subtitle: Text('${themeSettings.skin.label} · ${appearanceLabel(themeSettings.appearance)}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ThemesPage())),
                ),
                if (desktopWindow.available) ...[
                  ListTile(
                    leading: const Icon(Icons.picture_in_picture_alt_rounded),
                    title: Text(tr.miniPlayer),
                    subtitle: Text(tr.miniPlayerHelp),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: desktopWindow.enterMini,
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.push_pin_outlined),
                    title: Text(tr.alwaysOnTop),
                    subtitle: Text(tr.alwaysOnTopHelp),
                    value: desktopWindow.onTop,
                    onChanged: desktopWindow.setOnTop,
                  ),
                  if (Platform.isWindows)
                    SwitchListTile(
                      secondary: const Icon(Icons.blur_on_rounded),
                      title: Text(tr.windowEffect),
                      subtitle: Text(tr.windowEffectHelp),
                      value: desktopWindow.effectWanted,
                      onChanged: desktopWindow.setEffectWanted,
                    ),
                ],
                ],
              ),
              SettingsGroup(
                title: tr.language,
                children: [
                ListTile(
                  leading: const Icon(Icons.translate),
                  title: Text(tr.playerLanguage),
                  trailing: DropdownButton<AppLanguage>(
                    value: appLanguage.value,
                    underline: const SizedBox(),
                    items: [
                      DropdownMenuItem(value: AppLanguage.system, child: Text(tr.systemLanguage)),
                      // Each language is written in its own language, so it can always be recognized.
                      const DropdownMenuItem(value: AppLanguage.fr, child: Text('Français')),
                      const DropdownMenuItem(value: AppLanguage.en, child: Text('English')),
                    ],
                    onChanged: (l) => l == null ? null : setLanguage(l),
                  ),
                ),
                ],
              ),
              SettingsGroup(
                title: tr.alarmAndTimer,
                footer: tr.sleepTimerHelp,
                children: [
                ListTile(
                  leading: const Icon(Icons.alarm),
                  title: Text(tr.musicAlarm),
                  subtitle: Text(alarm.enabled ? tr.nextAlarm(alarm.nextText ?? '') : tr.off),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AlarmPage())),
                ),
                ],
              ),
              SettingsGroup(
                title: tr.soundAndLyrics,
                footer: tr.lyricsHelp,
                children: [
                ListTile(
                  leading: const Icon(Icons.equalizer),
                  title: Text(tr.equalizer),
                  subtitle: Text(!Equalizer.supported
                      ? tr.off
                      : !equalizer.enabled
                          ? tr.off
                          : (Equalizer.presets.where((p) => p.id == equalizer.presetId).firstOrNull?.label ?? tr.eqCustom)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EqualizerPage())),
                ),
                StatefulBuilder(
                  builder: (context, setState) => SwitchListTile(
                    secondary: const Icon(Icons.lyrics_outlined),
                    title: Text(tr.lyricsOnline),
                    subtitle: Text(tr.lyricsOnlineHelp),
                    value: LyricsFinder.onlineEnabled,
                    onChanged: (on) async {
                      await LyricsFinder.setOnlineEnabled(on);
                      setState(() {});
                    },
                  ),
                ),
                ],
              ),
              SettingsGroup(
                title: tr.albums,
                children: [
                ListTile(
                  leading: const Icon(Icons.source_outlined),
                  title: Text(tr.musicSources),
                  subtitle: Text(tr.musicSourcesSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openMusicSources(context),
                ),
                ListTile(
                  leading: const Icon(Icons.library_music_outlined),
                  title: Text(tr.bandcampAndSubsonic),
                  subtitle: Text(subsonic.isConfigured ? '${subsonic.displayName} · ${subsonic.username}' : tr.notConnected),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => AlbumsPage.openSubsonic(context),
                ),
                ],
              ),
              SettingsGroup(
                title: tr.podcasts,
                footer: tr.autoDownloadHelp,
                children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: Text(tr.newEpisodes),
                  subtitle: Text(tr.newEpisodesHelp),
                  value: podcasts.alerts,
                  onChanged: podcasts.setGlobalAlerts,
                ),
                ListTile(
                  leading: const Icon(Icons.download_outlined),
                  title: Text(tr.keptPerPodcast(podcasts.keepCount)),
                  subtitle: Text(tr.forAutoDownload),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(icon: const Icon(Icons.remove), onPressed: podcasts.keepCount > 1 ? () => podcasts.setKeepCount(podcasts.keepCount - 1) : null),
                    IconButton(icon: const Icon(Icons.add), onPressed: podcasts.keepCount < 10 ? () => podcasts.setKeepCount(podcasts.keepCount + 1) : null),
                  ]),
                ),
                ListTile(
                  leading: const Icon(Icons.sd_storage_outlined),
                  title: Text(tr.offlineListening),
                  subtitle: Text(tr.megabytesUsed((downloads.totalSize / 1e6).toStringAsFixed(0))),
                  trailing: downloads.files.isEmpty ? null : TextButton(onPressed: downloads.removeAll, child: Text(tr.deleteAll)),
                ),
                ],
              ),
              SettingsGroup(
                title: tr.yourListening,
                children: [
                ListTile(
                  leading: const Icon(Icons.bar_chart),
                  title: Text(tr.resetListening),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text(tr.resetListeningQuestion),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.cancel)),
                          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr.reset)),
                        ],
                      ),
                    );
                    if (ok == true) listening.reset();
                  },
                ),
                ],
              ),
              SettingsGroup(
                title: tr.myRadiosAndPodcasts,
                footer: tr.playerFolderHelp,
                children: [
                ListTile(
                  leading: const Icon(Icons.file_download_outlined),
                  title: Text(tr.importRadioPlaylist),
                  subtitle: Text(tr.playlistFormats),
                  onTap: () async {
                    final paths = await pickFiles();
                    if (paths.isEmpty) return;
                    final n = await stations.importFiles(paths);
                    if (context.mounted) snack(context, tr.radiosImportedCount(n));
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.playlist_add),
                  title: Text(tr.addDefaultSelection),
                  subtitle: Text(tr.addDefaultSelectionHelp),
                  onTap: () async {
                    final (r, p) = await addDefaultSelection();
                    if (context.mounted) snack(context, tr.defaultSelectionAdded(r, p));
                  },
                ),
                ListTile(leading: const Icon(Icons.folder_outlined), title: Text(tr.playerFolder), subtitle: Text(dataFolder.path)),
                ],
              ),
              SettingsGroup(
                title: 'Player',
                footer: hasSupportLink ? tr.supportHelp : null,
                children: [
                ListTile(leading: const Icon(Icons.waving_hand_outlined), title: Text(tr.seeWelcomeAgain), onTap: () => showWelcome(context)),
                ListTile(
                  leading: const Icon(Icons.copyright_outlined),
                  title: Text(tr.copyrightTitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CopyrightPage())),
                ),
                // Support on Ko-fi: free and optional, it unlocks nothing.
                if (hasSupportLink) ListTile(
                  // A little wider than the other icons, centered on the same axis so the texts stay aligned.
                  leading: const SizedBox(width: 24, height: 28, child: OverflowBox(maxWidth: 28, child: KofiMug())),
                  title: Text(tr.supportOnKofi, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(tr.supportOnKofiSubtitle),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => openLink(kofiUrl),
                ),
                ListTile(leading: const Icon(Icons.code), title: Text(tr.githubProject), trailing: const Icon(Icons.open_in_new, size: 18), onTap: () => openLink(githubUrl)),
                ListTile(leading: const Icon(Icons.bug_report_outlined), title: Text(tr.reportBug), trailing: const Icon(Icons.open_in_new, size: 18), onTap: () => openLink(issuesUrl)),
                ListTile(leading: const Icon(Icons.forum_outlined), title: Text(tr.shareIdea), trailing: const Icon(Icons.open_in_new, size: 18), onTap: () => openLink(discordUrl)),
                ListTile(leading: const Icon(Icons.info_outline), title: Text(tr.version), subtitle: Text(tr.versionBeta(appVersion, Platform.operatingSystem))),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                child: Text(tr.aboutPlayer, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// "Copyright and use" notice: Player only plays public streams and the user's own files.
class CopyrightPage extends StatelessWidget {
  const CopyrightPage({super.key});

  @override
  Widget build(BuildContext context) {
    final paragraphs = [tr.copyrightNoContent, tr.copyrightOwnFiles, tr.copyrightRights, tr.copyrightNoBypass, if (hasRecording) tr.copyrightRecording, tr.copyrightPrivacy];
    return Scaffold(
      appBar: AppBar(title: Text(tr.copyrightTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SelectionArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                for (final p in paragraphs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(p, style: const TextStyle(height: 1.4)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Group of settings, as in Windows 11: a title, a card with hairline separators between its rows,
/// and its help text under the card rather than between the rows.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.title, required this.children, this.footer});
  final String title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[];
    for (final c in children) {
      if (rows.isNotEmpty) rows.add(Divider(height: 1, indent: 56, color: scheme.outlineVariant));
      rows.add(c);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          header: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: scheme.onSurface)),
          ),
        ),
        Material(
          color: scheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PlayerDesign.radius), side: BorderSide(color: scheme.outlineVariant)),
          // Rows without their own rounding inside the card.
          child: ListTileTheme(
            data: ListTileTheme.of(context).copyWith(shape: const RoundedRectangleBorder(), iconColor: scheme.onSurfaceVariant),
            child: Column(children: rows),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(footer!, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5, height: 1.35)),
          ),
      ]),
    );
  }
}

/// Coffee mug on a coral tile, in Ko-fi's colors: the support link's picture.
class KofiMug extends StatelessWidget {
  const KofiMug({super.key, this.size = 28});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF7A6E), Color(0xFFFF5E5B)]),
      ),
      child: Icon(Icons.coffee_rounded, color: Colors.white, size: size * 0.64),
    );
  }
}
