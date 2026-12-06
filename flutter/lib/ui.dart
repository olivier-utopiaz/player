// Interface commune : navigation, mini lecteur, réglages, petits composants.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'albums_page.dart';
import 'alarm.dart';
import 'equalizer.dart';
import 'for_you.dart';
import 'lyrics.dart';
import 'now_playing.dart';
import 'offline.dart';
import 'player.dart';
import 'podcasts_page.dart';
import 'radios_page.dart';
import 'stats.dart';
import 'stores.dart';
import 'subsonic.dart';

// MARK: Petits outils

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

/// Pochette ou logo (adresse web ou fichier), sinon des initiales sur un dégradé.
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

/// Pastilles de filtre (style, thématique).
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
            child: ChoiceChip(label: const Text('Tous'), selected: selected == null, onSelected: (_) => onSelected(null)),
          ),
          for (final v in values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(v), selected: selected == v, onSelected: (_) => onSelected(selected == v ? null : v)),
            ),
        ]),
      );
}

// MARK: Accueil et navigation

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;

  static const _destinations = [
    (Icons.radio_outlined, Icons.radio, 'Radios'),
    (Icons.mic_none, Icons.mic, 'Podcasts'),
    (Icons.album_outlined, Icons.album, 'Albums'),
    (Icons.search, Icons.search, 'Rechercher'),
    (Icons.favorite_border, Icons.favorite, 'Pour toi'),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = const [RadiosPage(), PodcastsPage(), AlbumsPage(), SearchPage(), ForYouPage()];
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 720;
      final body = IndexedStack(index: _tab, children: pages);
      if (wide) {
        // Ordinateur : barre latérale sur un fond teinté, contenu dans un panneau arrondi,
        // mini lecteur flottant en bas.
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          backgroundColor: scheme.surfaceContainerHigh,
          body: Row(children: [
            NavigationRail(
              backgroundColor: Colors.transparent,
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              labelType: NavigationRailLabelType.all,
              minWidth: 88,
              groupAlignment: -0.9,
              leading: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 20),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [scheme.primary, Color.lerp(scheme.primary, Colors.black, 0.35)!],
                    ),
                    boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))],
                  ),
                  child: const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 26),
                ),
              ),
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3)),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                    border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                  ),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                    child: Material(color: scheme.surface, child: body),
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
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              for (final d in _destinations) NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
            ],
          ),
        ]),
      );
    });
  }
}

// MARK: Mini lecteur

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, this.floating = false});

  /// Sur ordinateur : carte arrondie et ombrée, avec le volume.
  final bool floating;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final c = player.current;
        if (c == null) return const SizedBox.shrink();
        final t = player.track;
        final episode = c.kind == MediaKind.episode;
        final scheme = Theme.of(context).colorScheme;
        final card = Material(
          color: floating ? scheme.surfaceContainerLowest : scheme.surfaceContainerHigh,
          elevation: floating ? 4 : 0,
          shadowColor: Colors.black38,
          borderRadius: floating ? BorderRadius.circular(16) : null,
          clipBehavior: floating ? Clip.antiAlias : Clip.none,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NowPlayingPage(), fullscreenDialog: true)),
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
                        Text(player.isLoading ? 'Connexion…' : (t != null ? '${t.artist} · ${c.title}' : (player.program ?? c.subtitle)),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  if (player.error != null && !player.isLoading)
                    TextButton.icon(
                      onPressed: player.toggle,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Réessayer'),
                    )
                  else if (player.isLoading)
                    const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                  else
                    IconButton(
                      iconSize: 32,
                      tooltip: player.isPlaying ? 'Pause' : 'Écouter',
                      icon: Icon(player.isPlaying ? (player.isLive ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded),
                      onPressed: player.toggle,
                    ),
                  IconButton(
                    tooltip: episode ? 'Avancer de 30 secondes' : 'Suivant',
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
                  if (floating)
                    IconButton(
                      tooltip: 'Grand lecteur',
                      icon: const Icon(Icons.open_in_full_rounded, size: 20),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NowPlayingPage(), fullscreenDialog: true)),
                    ),
                ]),
              ),
            ]),
          ),
        );
        if (!floating) return card;
        return Container(
          color: scheme.surfaceContainerHigh,
          padding: const EdgeInsets.fromLTRB(88, 8, 8, 8),
          child: card,
        );
      },
    );
  }
}

// MARK: Réglages

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListenableBuilder(
        listenable: Listenable.merge([alarm, podcasts, downloads, equalizer, subsonic]),
        builder: (context, _) => ListView(children: [
          const SectionHeader('Réveil et minuteur'),
          ListTile(
            leading: const Icon(Icons.alarm),
            title: const Text('Réveil en musique'),
            subtitle: Text(alarm.enabled ? 'Prochain réveil ${alarm.nextText ?? ''}' : 'Désactivé'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AlarmPage())),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text("Le minuteur (lune) se règle depuis le grand lecteur : il arrête la lecture au bout de quelques minutes ou à la fin de l'épisode, avec un fondu.",
                style: muted),
          ),
          const SectionHeader('Son et paroles'),
          ListTile(
            leading: const Icon(Icons.equalizer),
            title: const Text('Égaliseur'),
            subtitle: Text(!Equalizer.supported
                ? 'Pas encore disponible sous Windows'
                : !equalizer.enabled
                    ? 'Désactivé'
                    : (Equalizer.presets.where((p) => p.id == equalizer.presetId).firstOrNull?.name ?? 'Personnalisé')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EqualizerPage())),
          ),
          StatefulBuilder(
            builder: (context, setState) => SwitchListTile(
              secondary: const Icon(Icons.lyrics_outlined),
              title: const Text('Chercher les paroles sur internet (LRCLIB)'),
              subtitle: const Text("Seuls l'artiste, l'album, le titre et la durée du morceau sont envoyés"),
              value: LyricsFinder.onlineEnabled,
              onChanged: (on) async {
                await LyricsFinder.setOnlineEnabled(on);
                setState(() {});
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text("Les paroles s'affichent dans le grand lecteur, bouton Paroles. Un fichier .lrc du même nom posé à côté du morceau passe toujours en premier.",
                style: muted),
          ),
          const SectionHeader('Albums'),
          ListTile(
            leading: const Icon(Icons.library_music_outlined),
            title: const Text('Bandcamp et Subsonic'),
            subtitle: Text(subsonic.isConfigured ? '${subsonic.displayName} · ${subsonic.username}' : 'Non connecté'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => AlbumsPage.openSubsonic(context),
          ),
          const SectionHeader('Podcasts'),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: const Text('Nouveaux épisodes'),
            subtitle: const Text('Une alerte quand un podcast suivi publie un épisode'),
            value: podcasts.alerts,
            onChanged: podcasts.setGlobalAlerts,
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: Text('${podcasts.keepCount} épisode${podcasts.keepCount > 1 ? 's' : ''} gardé${podcasts.keepCount > 1 ? 's' : ''} par podcast'),
            subtitle: const Text('Pour le téléchargement automatique'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.remove), onPressed: podcasts.keepCount > 1 ? () => podcasts.setKeepCount(podcasts.keepCount - 1) : null),
              IconButton(icon: const Icon(Icons.add), onPressed: podcasts.keepCount < 10 ? () => podcasts.setKeepCount(podcasts.keepCount + 1) : null),
            ]),
          ),
          ListTile(
            leading: const Icon(Icons.sd_storage_outlined),
            title: const Text('Écoute hors ligne'),
            subtitle: Text('${(downloads.totalSize / 1e6).toStringAsFixed(0)} Mo utilisés'),
            trailing: downloads.files.isEmpty ? null : TextButton(onPressed: downloads.removeAll, child: const Text('Tout supprimer')),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text("Le téléchargement automatique s'active podcast par podcast, depuis son menu. Les épisodes écoutés sont retirés de l'appareil. Les nouveautés sont vérifiées quand Player est ouvert.",
                style: muted),
          ),
          const SectionHeader('Ton écoute'),
          ListTile(
            leading: const Icon(Icons.bar_chart),
            title: const Text("Remettre à zéro mon temps d'écoute"),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text("Remettre ton temps d'écoute à zéro ?"),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remettre à zéro')),
                  ],
                ),
              );
              if (ok == true) listening.reset();
            },
          ),
          const SectionHeader('Mes radios et mes podcasts'),
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('Importer une playlist de radios'),
            subtitle: const Text('.xspf (Player Mac, VLC), .m3u'),
            onTap: () async {
              final paths = await pickFiles();
              if (paths.isEmpty) return;
              final n = await stations.importFiles(paths);
              if (context.mounted) snack(context, '$n radio(s) importée(s).');
            },
          ),
          ListTile(leading: const Icon(Icons.folder_outlined), title: const Text('Dossier de Player'), subtitle: Text(dataFolder.path)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('Tes radios (radios.xspf) et tes podcasts (podcasts.opml) sont enregistrés dans ce dossier, au même format que Player Mac et VLC.',
                style: muted),
          ),
          const SectionHeader('Player'),
          ListTile(leading: const Icon(Icons.code), title: const Text('Le projet sur GitHub'), onTap: () => openLink(githubUrl)),
          ListTile(leading: const Icon(Icons.bug_report_outlined), title: const Text('Signaler un bug'), onTap: () => openLink(issuesUrl)),
          ListTile(leading: const Icon(Icons.forum_outlined), title: const Text('Partager une idée sur Discord'), onTap: () => openLink(discordUrl)),
          ListTile(leading: const Icon(Icons.info_outline), title: const Text('Version'), subtitle: Text('0.3 bêta · ${Platform.operatingSystem}')),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text("Player est un logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic). Ni compte, ni publicité, ni pistage : ton journal et ton temps d'écoute restent sur ton appareil.",
                style: muted),
          ),
        ]),
      ),
    );
  }
}
