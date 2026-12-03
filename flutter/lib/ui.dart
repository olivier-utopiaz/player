// Interface : radios, podcasts, recherche, réglages, mini lecteur et grand lecteur.

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import 'player.dart';
import 'stores.dart';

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
  final result = await FilePicker.platform.pickFiles(allowMultiple: true);
  return result?.files.map((f) => f.path).whereType<String>().toList() ?? [];
}

Future<void> openLink(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

final githubUrl = Uri.parse('https://github.com/olivier-utopiaz/player');
final issuesUrl = Uri.parse('https://github.com/olivier-utopiaz/player/issues');
final discordUrl = Uri.parse('https://discord.gg/ZUdKePDbz9');

/// Image distante (logo, pochette), ou des initiales sur un dégradé.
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
          : Text(_initials(label),
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: size * 0.32)),
    );
    final u = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: u == null || !u.startsWith('http')
            ? fallback
            : Image.network(u, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
      ),
    );
  }

  static String _initials(String s) {
    final words = s.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).take(2);
    return words.map((w) => w.substring(0, 1)).join().toUpperCase();
  }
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
    (Icons.search, Icons.search, 'Rechercher'),
    (Icons.settings_outlined, Icons.settings, 'Réglages'),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = const [RadiosPage(), PodcastsPage(), SearchPage(), SettingsPage()];
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 720;
      final body = IndexedStack(index: _tab, children: pages);
      if (wide) {
        return Scaffold(
          body: Row(children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ]),
          bottomNavigationBar: const MiniPlayer(),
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
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final c = player.current;
        if (c == null) return const SizedBox.shrink();
        final t = player.track;
        final episode = c.kind == MediaKind.episode;
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NowPlayingPage())),
            child: SafeArea(
              top: false,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  Art(url: player.coverUrl, label: c.title, size: 44, radius: 8),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(t?.title ?? c.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(t != null ? '${t.artist} · ${c.title}' : (player.program ?? c.subtitle),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  if (player.isLoading)
                    const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                  else
                    IconButton(
                      iconSize: 32,
                      tooltip: player.isPlaying ? 'Pause' : 'Écouter',
                      icon: Icon(player.isPlaying ? (player.isLive ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded),
                      onPressed: player.toggle,
                    ),
                  IconButton(
                    tooltip: episode ? 'Avancer de 30 secondes' : 'Radio suivante',
                    icon: Icon(episode ? Icons.forward_30 : Icons.skip_next_rounded),
                    onPressed: () => episode ? player.skip(30) : player.next(),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

// MARK: Grand lecteur

class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player, stations]),
      builder: (context, _) {
        final c = player.current;
        final t = player.track;
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down), onPressed: () => Navigator.pop(context)),
            actions: [
              PopupMenuButton<int>(
                tooltip: 'Arrêt programmé',
                icon: Icon(player.sleepAt == null ? Icons.bedtime_outlined : Icons.bedtime),
                onSelected: (m) => player.sleepAfter(m == 0 ? null : m),
                itemBuilder: (_) => [
                  if (player.sleepAt != null) const PopupMenuItem(value: 0, child: Text("Annuler l'arrêt programmé")),
                  for (final m in [15, 30, 45, 60, 90]) PopupMenuItem(value: m, child: Text('Dans $m minutes')),
                ],
              ),
            ],
          ),
          body: c == null
              ? const Center(child: Text('Choisis une radio ou un podcast pour commencer.'))
              : LayoutBuilder(builder: (context, box) {
                  final side = (box.maxWidth - 64).clamp(120.0, 420.0);
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
                    child: Column(children: [
                      Center(child: Art(url: player.coverUrl, label: c.title, size: side, radius: 18)),
                      const SizedBox(height: 24),
                      Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(t?.title ?? c.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(t?.artist ?? (player.program ?? c.subtitle), style: TextStyle(color: scheme.onSurfaceVariant)),
                            if (t != null) Text(c.title, style: Theme.of(context).textTheme.bodySmall),
                          ]),
                        ),
                        if (c.station != null)
                          stations.contains(c.station!.url)
                              ? IconButton(
                                  tooltip: stations.isFavorite(c.station!) ? 'Retirer des favoris' : 'Ajouter aux favoris',
                                  icon: Icon(stations.isFavorite(c.station!) ? Icons.star : Icons.star_border,
                                      color: stations.isFavorite(c.station!) ? Colors.amber : null),
                                  onPressed: () => stations.toggleFavorite(c.station!),
                                )
                              : IconButton(
                                  tooltip: 'Ajouter à mes radios',
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => stations.add(c.station!),
                                ),
                      ]),
                      if (player.error != null)
                        Padding(padding: const EdgeInsets.only(top: 8), child: Text(player.error!, style: TextStyle(color: scheme.error))),
                      if (c.kind == MediaKind.episode) const _ProgressBar(),
                      const SizedBox(height: 16),
                      _controls(c),
                      const SizedBox(height: 16),
                      if (t != null)
                        Wrap(spacing: 12, alignment: WrapAlignment.center, children: [
                          OutlinedButton.icon(onPressed: () => openLink(t.spotify), icon: const Icon(Icons.music_note), label: const Text('Spotify')),
                          OutlinedButton.icon(onPressed: () => openLink(t.appleMusic), icon: const Icon(Icons.library_music), label: const Text('Apple Music')),
                        ]),
                      if (player.sleepAt != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text('Arrêt programmé à ${TimeOfDay.fromDateTime(player.sleepAt!).format(context)}',
                              style: Theme.of(context).textTheme.bodySmall),
                        ),
                    ]),
                  );
                }),
        );
      },
    );
  }

  Widget _controls(Media c) {
    final episode = c.kind == MediaKind.episode;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      IconButton(
        iconSize: 40,
        tooltip: episode ? 'Reculer de 15 secondes' : 'Radio précédente',
        icon: Icon(episode ? Icons.replay_10 : Icons.skip_previous_rounded),
        onPressed: () => episode ? player.skip(-15) : player.previous(),
      ),
      const SizedBox(width: 24),
      player.isLoading
          ? const SizedBox(width: 72, height: 72, child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator()))
          : IconButton.filled(
              iconSize: 48,
              tooltip: player.isPlaying ? 'Pause' : 'Écouter',
              icon: Icon(player.isPlaying ? (player.isLive ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded),
              onPressed: player.toggle,
            ),
      const SizedBox(width: 24),
      IconButton(
        iconSize: 40,
        tooltip: episode ? 'Avancer de 30 secondes' : 'Radio suivante',
        icon: Icon(episode ? Icons.forward_30 : Icons.skip_next_rounded),
        onPressed: () => episode ? player.skip(30) : player.next(),
      ),
    ]);
  }
}

class _ProgressBar extends StatefulWidget {
  const _ProgressBar();

  @override
  State<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends State<_ProgressBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player.position, player.duration]),
      builder: (context, _) {
        final total = player.duration.value ?? Duration.zero;
        final max = total.inSeconds > 0 ? total.inSeconds.toDouble() : 1.0;
        final pos = (_drag ?? player.position.value.inSeconds.toDouble()).clamp(0.0, max);
        return Column(children: [
          Slider(
            value: pos,
            max: max,
            onChanged: (v) => setState(() => _drag = v),
            onChangeEnd: (v) {
              player.seek(Duration(seconds: v.round()));
              setState(() => _drag = null);
            },
          ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(formatDuration(Duration(seconds: pos.round()))),
            Text(total.inSeconds > 0 ? '-${formatDuration(total - Duration(seconds: pos.round()))}' : '--:--'),
          ]),
        ]);
      },
    );
  }
}

// MARK: Radios

class RadiosPage extends StatefulWidget {
  const RadiosPage({super.key});

  @override
  State<RadiosPage> createState() => _RadiosPageState();
}

class _RadiosPageState extends State<RadiosPage> {
  String _filter = '';

  Future<void> _import() async {
    final paths = await pickFiles();
    if (paths.isEmpty) return;
    final n = await stations.importFiles(paths);
    if (mounted) snack(context, n == 0 ? 'Aucune nouvelle radio dans ce fichier.' : n == 1 ? '1 radio importée.' : '$n radios importées.');
  }

  void _add() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StationEditor()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Radios'), actions: [
        IconButton(tooltip: 'Importer une playlist', icon: const Icon(Icons.file_download_outlined), onPressed: _import),
        IconButton(tooltip: 'Ajouter une radio', icon: const Icon(Icons.add), onPressed: _add),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([stations, player]),
        builder: (context, _) {
          if (stations.list.isEmpty) {
            return _Empty(
              icon: Icons.radio,
              title: "Aucune radio pour l'instant",
              text: "Cherche parmi plus de 50 000 radios dans l'onglet Rechercher, importe la playlist de Player Mac ou de VLC (.xspf, .m3u), ou ajoute une webradio avec son adresse.",
              actions: [
                FilledButton.icon(onPressed: _import, icon: const Icon(Icons.file_download_outlined), label: const Text('Importer une playlist')),
                OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Ajouter une radio')),
              ],
            );
          }
          final q = _filter.toLowerCase();
          final filtered = stations.list
              .where((s) => q.isEmpty || '${s.title} ${s.group} ${s.style}'.toLowerCase().contains(q))
              .toList();
          final children = <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: SearchBar(
                hintText: 'Filtrer mes radios',
                leading: const Icon(Icons.filter_list),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (v) => setState(() => _filter = v),
              ),
            ),
          ];
          if (q.isEmpty && stations.favoriteStations.isNotEmpty) {
            children.add(const _Header('Favoris'));
            children.addAll(stations.favoriteStations.map((s) => StationTile(s)));
          }
          for (final g in stations.groups) {
            final items = filtered.where((s) => s.group == g).toList();
            if (items.isEmpty) continue;
            children.add(_Header(g));
            children.addAll(items.map((s) => StationTile(s)));
          }
          children.add(const SizedBox(height: 24));
          return ListView(children: children);
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.text, this.actions = const []});
  final IconData icon;
  final String title, text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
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

class StationTile extends StatelessWidget {
  const StationTile(this.station, {super.key});
  final Station station;

  void _menu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(stations.isFavorite(station) ? Icons.star : Icons.star_border),
            title: Text(stations.isFavorite(station) ? 'Retirer des favoris' : 'Ajouter aux favoris'),
            onTap: () {
              stations.toggleFavorite(station);
              Navigator.pop(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit),
            title: const Text('Modifier'),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => StationEditor(original: station)));
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Supprimer'),
            onTap: () {
              stations.delete(station);
              Navigator.pop(context);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playing = player.current?.id == station.url && player.isPlaying;
    return ListTile(
      leading: Art(url: station.image, label: station.title),
      title: Text(station.cleanTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: station.style.isEmpty ? null : Text(station.style, maxLines: 1),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (playing) Icon(Icons.graphic_eq, color: Theme.of(context).colorScheme.primary),
        IconButton(tooltip: 'Options', icon: const Icon(Icons.more_vert), onPressed: () => _menu(context)),
      ]),
      onTap: () => player.playStation(station),
      onLongPress: () => _menu(context),
    );
  }
}

class StationEditor extends StatefulWidget {
  const StationEditor({super.key, this.original});
  final Station? original;

  @override
  State<StationEditor> createState() => _StationEditorState();
}

class _StationEditorState extends State<StationEditor> {
  late final _title = TextEditingController(text: widget.original?.title ?? '');
  late final _url = TextEditingController(text: widget.original?.url ?? '');
  late final _group = TextEditingController(text: widget.original?.group ?? '');
  late final _style = TextEditingController(text: widget.original?.style ?? '');
  late final _image = TextEditingController(text: widget.original?.image ?? '');

  bool get _valid =>
      _title.text.trim().isNotEmpty && (_url.text.startsWith('http://') || _url.text.startsWith('https://'));

  void _save() {
    final s = Station(
      title: _title.text.trim(),
      url: _url.text.trim(),
      group: _group.text.trim().isEmpty ? 'Mes ajouts' : _group.text.trim(),
      style: _style.text.trim(),
      image: _image.text.trim(),
    );
    final o = widget.original;
    if (o == null) {
      stations.add(s);
    } else {
      stations.update(o, s);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.original == null ? 'Nouvelle radio' : 'Modifier'),
        actions: [TextButton(onPressed: _valid ? _save : null, child: const Text('Enregistrer'))],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _title, decoration: const InputDecoration(labelText: 'Nom'), onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Adresse du flux (https://…)'),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        TextField(controller: _group, decoration: const InputDecoration(labelText: 'Catégorie (ex. FIP, Hip-Hop, Angleterre)')),
        if (stations.groups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              for (final g in stations.groups) ActionChip(label: Text(g), onPressed: () => setState(() => _group.text = g)),
            ]),
          ),
        const SizedBox(height: 12),
        TextField(controller: _style, decoration: const InputDecoration(labelText: 'Style (facultatif)')),
        const SizedBox(height: 12),
        TextField(
            controller: _image,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: 'Adresse du logo (facultatif)', helperText: 'Sans logo, Player affiche les initiales de la radio.')),
      ]),
    );
  }
}

// MARK: Recherche de radios

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();
  List<RadioResult> _results = [];
  bool _searching = false;
  bool _searched = false;

  static const _ideas = ['FIP', 'Jazz', 'Hip-Hop', 'Reggae', 'Soul', 'Rock', 'Classique', 'Electro', 'Lo-fi', 'France Inter'];

  Future<void> _run([String? q]) async {
    if (q != null) _query.text = q;
    final text = _query.text.trim();
    if (text.isEmpty) return;
    setState(() => _searching = true);
    final found = await RadioBrowser.search(text);
    if (!mounted || text != _query.text.trim()) return;
    setState(() {
      _results = found;
      _searching = false;
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rechercher')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SearchBar(
            controller: _query,
            hintText: 'Nom, ville ou style',
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            onSubmitted: (_) => _run(),
          ),
        ),
        Expanded(
          child: _searching
              ? const Center(child: CircularProgressIndicator())
              : _results.isEmpty
                  ? (_searched
                      ? const Center(child: Text('Aucune radio trouvée.'))
                      : ListView(padding: const EdgeInsets.all(16), children: [
                          const Text("Plus de 50 000 radios du monde entier, grâce à l'annuaire libre radio-browser.info."),
                          const SizedBox(height: 16),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            for (final i in _ideas) ActionChip(label: Text(i), onPressed: () => _run(i)),
                          ]),
                        ]))
                  : ListenableBuilder(
                      listenable: Listenable.merge([stations, player]),
                      builder: (context, _) => ListView.builder(
                        itemCount: _results.length,
                        itemBuilder: (context, i) {
                          final r = _results[i];
                          final s = r.station;
                          final added = stations.contains(s.url);
                          final playing = player.current?.id == s.url && player.isPlaying;
                          return ListTile(
                            leading: Art(url: s.image, label: s.title),
                            title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(r.details, maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (playing) Icon(Icons.graphic_eq, color: Theme.of(context).colorScheme.primary),
                              IconButton(
                                tooltip: added ? 'Déjà dans mes radios' : 'Ajouter à mes radios',
                                icon: Icon(added ? Icons.check_circle : Icons.add_circle_outline,
                                    color: added ? Colors.green : null),
                                onPressed: added ? null : () => stations.add(s),
                              ),
                            ]),
                            onTap: () => player.playStation(s),
                          );
                        },
                      ),
                    ),
        ),
      ]),
    );
  }
}

// MARK: Podcasts

class PodcastsPage extends StatelessWidget {
  const PodcastsPage({super.key});

  Future<void> _import(BuildContext context) async {
    final paths = await pickFiles();
    if (paths.isEmpty) return;
    final n = await podcasts.importOpml(paths);
    if (context.mounted) {
      snack(context, n == 0 ? 'Aucun nouveau podcast dans ce fichier.' : n == 1 ? '1 podcast importé.' : '$n podcasts importés.');
    }
  }

  void _search(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PodcastSearchPage()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Podcasts'), actions: [
        IconButton(tooltip: 'Importer un fichier OPML', icon: const Icon(Icons.file_download_outlined), onPressed: () => _import(context)),
        IconButton(tooltip: 'Chercher un podcast', icon: const Icon(Icons.add), onPressed: () => _search(context)),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([podcasts, player]),
        builder: (context, _) {
          if (podcasts.list.isEmpty) {
            return _Empty(
              icon: Icons.mic,
              title: "Aucun podcast pour l'instant",
              text: "Cherche un podcast dans l'annuaire d'Apple Podcasts, ou importe tes abonnements depuis Player Mac ou une autre app (fichier .opml).",
              actions: [
                FilledButton.icon(onPressed: () => _search(context), icon: const Icon(Icons.search), label: const Text('Chercher un podcast')),
                OutlinedButton.icon(onPressed: () => _import(context), icon: const Icon(Icons.file_download_outlined), label: const Text('Importer un fichier OPML')),
              ],
            );
          }
          final latest = podcasts.latest;
          return RefreshIndicator(
            onRefresh: podcasts.refresh,
            child: ListView(children: [
              const _Header('Mes podcasts'),
              SizedBox(
                height: 170,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: podcasts.list.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, i) {
                    final p = podcasts.list[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastPage(feedUrl: p.feedUrl))),
                      child: SizedBox(
                        width: 120,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Art(url: p.artwork, label: p.title, size: 120, radius: 12, icon: Icons.mic),
                          const SizedBox(height: 6),
                          Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              const _Header('Derniers épisodes'),
              if (podcasts.loading && latest.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              for (final e in latest) EpisodeTile(e, showPodcast: true),
              const SizedBox(height: 24),
            ]),
          );
        },
      ),
    );
  }
}

class EpisodeTile extends StatelessWidget {
  const EpisodeTile(this.episode, {super.key, this.showPodcast = false});
  final Episode episode;
  final bool showPodcast;

  static const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

  String get _details {
    final d = episode.date?.toLocal();
    return [
      if (showPodcast) episode.podcastTitle,
      if (d != null) '${d.day} ${_months[d.month - 1]} ${d.year}',
      if (episode.duration != null) formatDuration(episode.duration!),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final playing = player.current?.id == episode.audioUrl && player.isPlaying;
    final played = EpisodeProgress.isPlayed(episode.audioUrl);
    final fraction = EpisodeProgress.fraction(episode.audioUrl);
    return ListTile(
      leading: Art(url: episode.artwork, label: episode.podcastTitle, size: 52, icon: Icons.mic),
      title: Text(episode.title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w600, color: played ? Theme.of(context).colorScheme.outline : null)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_details, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (fraction != null && fraction > 0) Padding(padding: const EdgeInsets.only(top: 4), child: LinearProgressIndicator(value: fraction)),
      ]),
      trailing: IconButton(
        iconSize: 32,
        tooltip: playing ? 'Pause' : 'Écouter',
        icon: Icon(playing ? Icons.pause_circle_filled : Icons.play_circle_filled, color: Theme.of(context).colorScheme.primary),
        onPressed: () => playing ? player.pause() : player.playEpisode(episode),
      ),
      onLongPress: () {
        EpisodeProgress.markPlayed(episode.audioUrl);
        snack(context, 'Épisode marqué comme écouté.');
      },
    );
  }
}

class PodcastPage extends StatelessWidget {
  const PodcastPage({super.key, required this.feedUrl});
  final String feedUrl;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([podcasts, player]),
      builder: (context, _) {
        final p = podcasts.find(feedUrl);
        if (p == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Podcast introuvable.')));
        return Scaffold(
          appBar: AppBar(title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis), actions: [
            PopupMenuButton<String>(
              onSelected: (_) async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: Text('Se désabonner de ${p.title} ?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
                      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Se désabonner')),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  podcasts.unsubscribe(p);
                  Navigator.pop(context);
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'unsubscribe', child: Text('Se désabonner'))],
            ),
          ]),
          body: ListView(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Art(url: p.artwork, label: p.title, size: 110, radius: 14, icon: Icons.mic),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.title, style: Theme.of(context).textTheme.titleMedium),
                    if (p.author.isNotEmpty) Text(p.author, style: Theme.of(context).textTheme.bodySmall),
                    Text('${p.episodes.length} épisodes', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ]),
            ),
            if (!p.loaded) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            for (final e in p.episodes) EpisodeTile(e),
          ]),
        );
      },
    );
  }
}

class PodcastSearchPage extends StatefulWidget {
  const PodcastSearchPage({super.key});

  @override
  State<PodcastSearchPage> createState() => _PodcastSearchPageState();
}

class _PodcastSearchPageState extends State<PodcastSearchPage> {
  final _query = TextEditingController();
  List<PodcastResult> _results = [];
  bool _searching = false;

  Future<void> _run() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    final found = await PodcastDirectory.search(q);
    if (!mounted) return;
    setState(() {
      _results = found;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chercher un podcast')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SearchBar(
            controller: _query,
            hintText: 'Podcast, émission, auteur',
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            onSubmitted: (_) => _run(),
          ),
        ),
        Expanded(
          child: _searching
              ? const Center(child: CircularProgressIndicator())
              : ListenableBuilder(
                  listenable: podcasts,
                  builder: (context, _) => ListView.builder(
                    itemCount: _results.length,
                    itemBuilder: (context, i) {
                      final r = _results[i];
                      final subscribed = podcasts.isSubscribed(r.feedUrl);
                      return ListTile(
                        leading: Art(url: r.artwork, label: r.title, size: 52, icon: Icons.mic),
                        title: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(r.author, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: subscribed
                            ? const OutlinedButton(onPressed: null, child: Text('Abonné'))
                            : FilledButton.tonal(
                                onPressed: () => podcasts.subscribe(r.title, r.feedUrl, r.artwork),
                                child: const Text("S'abonner")),
                      );
                    },
                  ),
                ),
        ),
      ]),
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
      body: ListView(children: [
        const _Header('Mes radios et mes podcasts'),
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
        ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: const Text('Dossier de Player'),
          subtitle: Text(dataFolder.path),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            "Tes radios (radios.xspf) et tes podcasts (podcasts.opml) sont enregistrés dans ce dossier, au même format que Player Mac et VLC.",
            style: muted,
          ),
        ),
        const _Header('Player'),
        ListTile(leading: const Icon(Icons.code), title: const Text('Le projet sur GitHub'), onTap: () => openLink(githubUrl)),
        ListTile(leading: const Icon(Icons.bug_report_outlined), title: const Text('Signaler un bug'), onTap: () => openLink(issuesUrl)),
        ListTile(leading: const Icon(Icons.forum_outlined), title: const Text('Partager une idée sur Discord'), onTap: () => openLink(discordUrl)),
        const ListTile(leading: Icon(Icons.info_outline), title: Text('Version'), subtitle: Text('0.1 bêta')),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Player est un logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic). Ni compte, ni publicité, ni statistiques.',
            style: muted,
          ),
        ),
      ]),
    );
  }
}
