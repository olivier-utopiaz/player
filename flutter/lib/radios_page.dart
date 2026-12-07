// Radios tab: favorites as thumbnails, list or grid by category, search in the worldwide directory.

import 'package:flutter/material.dart';

import 'l10n/l10n.dart';
import 'models.dart';
import 'music_info.dart' show RadioLogoPage;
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
    if (mounted) snack(context, tr.importedRadios(n));
  }

  void _add() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StationEditor()));

  /// Search for a radio station in the worldwide directory, like "Find a radio station" on Mac.
  void _searchWeb([String? q]) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => SearchPage(initialQuery: q, standalone: true)));

  void _organize() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FavoritesPage()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr.radios), actions: [
        IconButton(tooltip: tr.searchRadioOnWeb, icon: const Icon(Icons.travel_explore), onPressed: _searchWeb),
        IconButton(
          tooltip: _grid ? tr.showAsList : tr.showAsGrid,
          icon: Icon(_grid ? Icons.view_list : Icons.grid_view),
          onPressed: () => setState(() => prefs.setString('radios-layout', _grid ? 'liste' : 'grille')),
        ),
        IconButton(tooltip: tr.importPlaylist, icon: const Icon(Icons.file_download_outlined), onPressed: _import),
        IconButton(tooltip: tr.addRadio, icon: const Icon(Icons.add), onPressed: _add),
        const SettingsButton(),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([stations, player]),
        builder: (context, _) {
          if (stations.list.isEmpty) {
            return EmptyState(
              icon: Icons.radio,
              title: tr.noRadiosYet,
              text: tr.noRadiosHelp,
              actions: [
                FilledButton.icon(onPressed: _searchWeb, icon: const Icon(Icons.travel_explore), label: Text(tr.searchRadioOnWeb)),
                OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.file_download_outlined), label: Text(tr.importPlaylist)),
                OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: Text(tr.addRadio)),
              ],
            );
          }
          final q = _filter.toLowerCase();
          final filtered = stations.list.where((s) => q.isEmpty || '${s.title} ${s.group} ${trData(s.group)} ${s.style}'.toLowerCase().contains(q)).toList();
          final children = <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: SearchBar(
                hintText: tr.filterRadios,
                leading: const Icon(Icons.filter_list),
                elevation: const WidgetStatePropertyAll(0),
                onChanged: (v) => setState(() => _filter = v),
              ),
            ),
          ];
          if (q.isEmpty && stations.favoriteStations.isNotEmpty) {
            children.add(SectionHeader(tr.favorites, trailing: TextButton(onPressed: _organize, child: Text(tr.organize))));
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
            if (stations.groups.length > 1 || stations.favoriteStations.isNotEmpty) children.add(SectionHeader(trData(g)));
            if (_grid) {
              children.add(Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 14, runSpacing: 14, children: [for (final s in items) StationCard(s)]),
              ));
            } else {
              children.addAll(items.map((s) => StationTile(s)));
            }
          }
          // Nothing in my stations: offer to search the web.
          if (q.isNotEmpty && filtered.isEmpty) {
            children.add(Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Text(tr.noRadioFound),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _searchWeb(_filter.trim()),
                  icon: const Icon(Icons.travel_explore),
                  label: Text(tr.searchOnWebFor(_filter.trim())),
                ),
              ]),
            ));
          }
          children.add(const SizedBox(height: 24));
          return ListView(children: children);
        },
      ),
    );
  }
}

/// A radio station as a thumbnail: large logo and name (favorites and grid mode).
class StationCard extends StatelessWidget {
  const StationCard(this.station, {super.key});
  final Station station;

  @override
  Widget build(BuildContext context) {
    final playing = player.current?.id == station.url && player.isPlaying;
    return SizedBox(
      width: 100,
      child: GestureDetector(
        onSecondaryTapUp: (d) => StationTile.openMenu(context, station, at: d.globalPosition),
        child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => player.playStation(station),
        onLongPress: () => StationTile.openMenu(context, station),
        child: Column(children: [
          Stack(children: [
            EditableArt(
              contextMenu: false,
              tooltip: tr.changeLogo,
              onEdit: () => StationTile.changeLogo(context, station),
              child: Art(url: station.image, label: station.title, size: 100, radius: 14),
            ),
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
      ),
    );
  }
}

/// Organize favorites: drag to change the order.
class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr.myFavorites)),
      body: ListenableBuilder(
        listenable: stations,
        builder: (context, _) {
          final favs = stations.favoriteStations;
          if (favs.isEmpty) {
            return EmptyState(icon: Icons.star_outline, title: tr.noFavorites, text: tr.noFavoritesHelp);
          }
          return ReorderableListView(
            onReorder: stations.moveFavorite,
            header: Padding(
              padding: EdgeInsets.all(16),
              child: Text(tr.favoritesOrderHelp),
            ),
            children: [
              for (final s in favs)
                ListTile(
                  key: ValueKey(s.url),
                  leading: Art(url: s.image, label: s.title, size: 40),
                  title: Text(s.cleanTitle),
                  trailing: IconButton(tooltip: tr.remove, icon: const Icon(Icons.star), onPressed: () => stations.toggleFavorite(s)),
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

  /// Station menu: right click (next to the pointer), long press or the ⋮ button.
  static void openMenu(BuildContext context, Station station, {Offset? at}) {
    showActions(context, at: at, [
      (
        stations.isFavorite(station) ? Icons.star : Icons.star_border,
        stations.isFavorite(station) ? tr.removeFromFavorites : tr.addToFavorites,
        () => stations.toggleFavorite(station)
      ),
      (Icons.edit, tr.edit, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StationEditor(original: station)))),
      (Icons.image_search, tr.changeLogo, () => changeLogo(context, station)),
      (Icons.delete_outline, tr.delete, () => stations.delete(station)),
    ]);
  }

  /// Logo search on the web or image from the disk, as on Mac.
  static Future<void> changeLogo(BuildContext context, Station station) async {
    final url = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => RadioLogoPage(name: station.cleanTitle, current: station.image)));
    if (url != null) {
      stations.update(station, Station(title: station.title, url: station.url, group: station.group, style: station.style, image: url));
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = player.current?.id == station.url;
    final playing = current && player.isPlaying;
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onSecondaryTapUp: (d) => openMenu(context, station, at: d.globalPosition),
      child: ListTile(
      selected: current,
      selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.35),
      selectedColor: scheme.onSurface,
      leading: EditableArt(
        contextMenu: false,
        tooltip: tr.changeLogo,
        onEdit: () => changeLogo(context, station),
        child: Art(url: station.image, label: station.title),
      ),
      title: Text(station.cleanTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: station.style.isEmpty ? null : Text(station.style, maxLines: 1),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (current && player.isLoading)
          const Padding(padding: EdgeInsets.all(4), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
        else if (playing)
          Icon(Icons.graphic_eq, color: scheme.primary),
        IconButton(tooltip: tr.options, icon: const Icon(Icons.more_vert), onPressed: () => openMenu(context, station)),
      ]),
      onTap: () => player.playStation(station),
      onLongPress: () => openMenu(context, station),
    ),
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
        title: Text(widget.original == null ? tr.newRadio : tr.edit),
        actions: [TextButton(onPressed: _valid ? _save : null, child: Text(tr.save))],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _title, decoration: InputDecoration(labelText: tr.name), onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(labelText: tr.streamAddress),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        TextField(controller: _group, decoration: InputDecoration(labelText: tr.categoryHint)),
        if (stations.groups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              for (final g in stations.groups) ActionChip(label: Text(trData(g)), onPressed: () => setState(() => _group.text = g)),
            ]),
          ),
        const SizedBox(height: 12),
        TextField(controller: _style, decoration: InputDecoration(labelText: tr.styleOptional)),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 12),
            child: Art(url: _image.text.trim(), label: _title.text.trim().isEmpty ? '?' : _title.text.trim(), size: 48, radius: 8, icon: Icons.radio),
          ),
          Expanded(
            child: TextField(
                controller: _image,
                keyboardType: TextInputType.url,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                    labelText: tr.logoOptional, helperText: tr.logoHelp)),
          ),
        ]),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.image_search),
            label: Text(tr.searchLogoOnWeb),
            onPressed: () async {
              final name = _title.text.trim();
              final url = await Navigator.of(context).push<String>(
                  MaterialPageRoute(builder: (_) => RadioLogoPage(name: name.isEmpty ? _url.text.trim() : name, current: _image.text.trim())));
              if (url != null) setState(() => _image.text = url);
            },
          ),
        ),
      ]),
    );
  }
}

// MARK: Radio search

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialQuery, this.standalone = false});

  /// Search started as soon as it opens (from the Radios filter).
  final String? initialQuery;

  /// Opened on top of Radios (back button), rather than as a tab.
  final bool standalone;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();
  List<RadioResult> _results = [];
  bool _searching = false;
  bool _searched = false;

  static List<String> get _ideas => ['FIP', 'Jazz', 'Hip-Hop', 'Reggae', 'Soul', 'Rock', tr.ideaClassical, 'Electro', 'Lo-fi', 'France Inter'];

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    if (q != null && q.trim().isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _run(q));
  }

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
      appBar: AppBar(title: Text(widget.standalone ? tr.searchRadioOnWeb : tr.search), actions: [if (!widget.standalone) const SettingsButton()]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SearchBar(
            controller: _query,
            autoFocus: widget.standalone && widget.initialQuery == null,
            hintText: tr.radioSearchHint,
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
                      ? Center(child: Text(tr.noRadioFound))
                      : ListView(padding: const EdgeInsets.all(16), children: [
                          Text(tr.radioBrowserHelp),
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
                                tooltip: added ? tr.alreadyInMyRadios : tr.addToMyRadios,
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

