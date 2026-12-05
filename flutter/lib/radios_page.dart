// Onglet Radios : favoris en vignettes, liste ou grille par catégorie, recherche dans l'annuaire mondial.

import 'package:flutter/material.dart';

import 'models.dart';
import 'player.dart';
import 'stores.dart';
import 'ui.dart';

class RadiosPage extends StatefulWidget {
  const RadiosPage({super.key});

  @override
  State<RadiosPage> createState() => _RadiosPageState();
}

class _RadiosPageState extends State<RadiosPage> {
  String _filter = '';
  bool get _grid => prefs.getString('radios-layout') == 'grille';

  Future<void> _import() async {
    final paths = await pickFiles();
    if (paths.isEmpty) return;
    final n = await stations.importFiles(paths);
    if (mounted) snack(context, n == 0 ? 'Aucune nouvelle radio dans ce fichier.' : n == 1 ? '1 radio importée.' : '$n radios importées.');
  }

  void _add() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StationEditor()));

  void _organize() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FavoritesPage()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Radios'), actions: [
        IconButton(
          tooltip: _grid ? 'Afficher en liste' : 'Afficher en grille',
          icon: Icon(_grid ? Icons.view_list : Icons.grid_view),
          onPressed: () => setState(() => prefs.setString('radios-layout', _grid ? 'liste' : 'grille')),
        ),
        IconButton(tooltip: 'Importer une playlist', icon: const Icon(Icons.file_download_outlined), onPressed: _import),
        IconButton(tooltip: 'Ajouter une radio', icon: const Icon(Icons.add), onPressed: _add),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([stations, player]),
        builder: (context, _) {
          if (stations.list.isEmpty) {
            return EmptyState(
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
          final filtered = stations.list.where((s) => q.isEmpty || '${s.title} ${s.group} ${s.style}'.toLowerCase().contains(q)).toList();
          final children = <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: SearchBar(
                hintText: 'Filtrer mes radios',
                leading: const Icon(Icons.filter_list),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (v) => setState(() => _filter = v),
              ),
            ),
          ];
          if (q.isEmpty && stations.favoriteStations.isNotEmpty) {
            children.add(SectionHeader('Favoris', trailing: TextButton(onPressed: _organize, child: const Text('Organiser'))));
            children.add(SizedBox(
              height: 150,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                for (final s in stations.favoriteStations) Padding(padding: const EdgeInsets.only(right: 14), child: StationCard(s)),
              ]),
            ));
          }
          for (final g in stations.groups) {
            final items = filtered.where((s) => s.group == g).toList();
            if (items.isEmpty) continue;
            if (stations.groups.length > 1 || stations.favoriteStations.isNotEmpty) children.add(SectionHeader(g));
            if (_grid) {
              children.add(Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 14, runSpacing: 14, children: [for (final s in items) StationCard(s)]),
              ));
            } else {
              children.addAll(items.map((s) => StationTile(s)));
            }
          }
          children.add(const SizedBox(height: 24));
          return ListView(children: children);
        },
      ),
    );
  }
}

/// Une radio en vignette : grand logo et nom (favoris et mode grille).
class StationCard extends StatelessWidget {
  const StationCard(this.station, {super.key});
  final Station station;

  @override
  Widget build(BuildContext context) {
    final playing = player.current?.id == station.url && player.isPlaying;
    return SizedBox(
      width: 100,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => player.playStation(station),
        onLongPress: () => StationTile.openMenu(context, station),
        child: Column(children: [
          Stack(children: [
            Art(url: station.image, label: station.title, size: 100, radius: 14),
            if (playing)
              Positioned(
                right: 6,
                bottom: 6,
                child: CircleAvatar(radius: 13, backgroundColor: Colors.black54, child: Icon(Icons.graphic_eq, size: 16, color: Colors.white)),
              ),
          ]),
          const SizedBox(height: 6),
          Text(station.cleanTitle, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500)),
        ]),
      ),
    );
  }
}

/// Organiser les favoris : glisser pour changer l'ordre.
class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes favoris')),
      body: ListenableBuilder(
        listenable: stations,
        builder: (context, _) {
          final favs = stations.favoriteStations;
          if (favs.isEmpty) {
            return const EmptyState(icon: Icons.star_outline, title: 'Aucun favori', text: "Touche l'étoile dans le grand lecteur, ou garde le doigt sur une radio.");
          }
          return ReorderableListView(
            onReorder: stations.moveFavorite,
            header: const Padding(
              padding: EdgeInsets.all(16),
              child: Text("Glisse une radio pour changer l'ordre. La première est celle proposée par défaut au réveil."),
            ),
            children: [
              for (final s in favs)
                ListTile(
                  key: ValueKey(s.url),
                  leading: Art(url: s.image, label: s.title, size: 40),
                  title: Text(s.cleanTitle),
                  trailing: IconButton(tooltip: 'Retirer', icon: const Icon(Icons.star), onPressed: () => stations.toggleFavorite(s)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class StationTile extends StatelessWidget {
  const StationTile(this.station, {super.key});
  final Station station;

  static void openMenu(BuildContext context, Station station) {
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
    final current = player.current?.id == station.url;
    final playing = current && player.isPlaying;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      selected: current,
      selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.35),
      selectedColor: scheme.onSurface,
      leading: Art(url: station.image, label: station.title),
      title: Text(station.cleanTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: station.style.isEmpty ? null : Text(station.style, maxLines: 1),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (current && player.isLoading)
          const Padding(padding: EdgeInsets.all(4), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
        else if (playing)
          Icon(Icons.graphic_eq, color: scheme.primary),
        IconButton(tooltip: 'Options', icon: const Icon(Icons.more_vert), onPressed: () => openMenu(context, station)),
      ]),
      onTap: () => player.playStation(station),
      onLongPress: () => openMenu(context, station),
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

