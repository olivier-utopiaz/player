// Onglet Albums : « Mes dossiers », parcourus dossier par dossier (Style › Artiste › Album), sans attente.

import 'package:flutter/material.dart';

import 'folders.dart';
import 'genre_art.dart';
import 'music_info.dart';
import 'nextcloud.dart';
import 'player.dart';
import 'stats.dart';
import 'subsonic.dart';
import 'subsonic_page.dart';
import 'ui.dart';

class AlbumsPage extends StatelessWidget {
  const AlbumsPage({super.key});

  Future<void> _pick(BuildContext context) async {
    final error = await folders.pick();
    if (error != null && context.mounted) snack(context, error);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([folders, subsonic]),
      builder: (context, _) {
        if (folders.roots.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Albums')),
            body: EmptyState(
              icon: Icons.create_new_folder_outlined,
              title: 'Ajoute ton dossier de musique',
              text: 'Choisis le dossier où sont rangés tes albums, par style, artiste puis album. Sur Windows, ça peut être un dossier '
                  'synchronisé par iCloud, OneDrive ou Google Drive. Avec Nextcloud, Player lit tes morceaux en direct, sans les télécharger.',
              actions: [
                FilledButton.icon(onPressed: () => _pick(context), icon: const Icon(Icons.folder_open), label: const Text('Choisir un dossier')),
                OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage())),
                    icon: const Icon(Icons.cloud_outlined),
                    label: const Text('Connecter Nextcloud')),
                OutlinedButton.icon(
                    onPressed: () => openSubsonic(context),
                    icon: const Icon(Icons.library_music_outlined),
                    label: Text(subsonic.isConfigured ? subsonic.displayName : 'Bandcamp ou Subsonic')),
              ],
            ),
          );
        }
        if (folders.roots.length == 1) return FolderPage(path: folders.roots.first, isRoot: true);
        return Scaffold(
          appBar: AppBar(title: const Text('Albums'), actions: actions(context)),
          body: GridView.extent(
            maxCrossAxisExtent: 130,
            padding: const EdgeInsets.all(16),
            mainAxisSpacing: 16,
            crossAxisSpacing: 14,
            childAspectRatio: 0.82,
            children: [for (final r in folders.roots) FolderTile(path: r)],
          ),
        );
      },
    );
  }

  /// Bandcamp ou serveur Subsonic : la collection si l'on est connecté, sinon l'écran de connexion.
  static void openSubsonic(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => subsonic.isConfigured ? const SubsonicLibraryPage() : const SubsonicConnectPage()));

  /// Boutons de la barre des Albums : la collection Bandcamp (une fois connecté) et le menu.
  static List<Widget> actions(BuildContext context) => [
        if (subsonic.isConfigured)
          TextButton.icon(
            onPressed: () => openSubsonic(context),
            icon: const Icon(Icons.library_music_outlined, size: 20),
            label: Text(subsonic.displayName),
          ),
        _menu(context),
      ];

  static Widget _menu(BuildContext context) => PopupMenuButton<String>(
        onSelected: (v) async {
          if (v == 'add') {
            final error = await folders.pick();
            if (error != null && context.mounted) snack(context, error);
          } else if (v == 'nextcloud') {
            if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage()));
          } else if (v == 'subsonic') {
            if (context.mounted) openSubsonic(context);
          } else if (v == 'manage') {
            if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FoldersManagePage()));
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'add', child: Text('Ajouter un dossier')),
          PopupMenuItem(value: 'nextcloud', child: Text('Ajouter Nextcloud')),
          PopupMenuItem(value: 'subsonic', child: Text('Bandcamp ou Subsonic')),
          PopupMenuItem(value: 'manage', child: Text('Gérer mes dossiers')),
        ],
      );
}

/// Un dossier : ses sous-dossiers en vignettes, ou l'album s'il contient des morceaux.
class FolderPage extends StatefulWidget {
  const FolderPage({super.key, required this.path, this.isRoot = false});
  final String path;
  final bool isRoot;

  @override
  State<FolderPage> createState() => _FolderPageState();
}

class _FolderPageState extends State<FolderPage> {
  @override
  void initState() {
    super.initState();
    folders.list(widget.path);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([folders, player, subsonic]),
      builder: (context, _) {
        final entries = folders.cached(widget.path);
        final title = widget.isRoot ? 'Albums' : FolderLibrary.nameOf(widget.path);
        if (entries == null) {
          return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
        }
        if (entries.any((e) => e.isAudio)) return _album(folders.album(widget.path, entries));
        final dirs = entries.where((e) => e.isDir).toList();
        return Scaffold(
          appBar: AppBar(title: Text(title), actions: widget.isRoot ? AlbumsPage.actions(context) : null),
          body: RefreshIndicator(
            onRefresh: () => folders.list(widget.path, refresh: true),
            child: dirs.isEmpty
                ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Ce dossier ne contient ni morceaux ni sous-dossiers.')))])
                : GridView.extent(
                    maxCrossAxisExtent: 130,
                    padding: const EdgeInsets.all(16),
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.82,
                    children: [for (final d in dirs) FolderTile(path: FolderLibrary.join(widget.path, d.name))],
                  ),
          ),
        );
      },
    );
  }

  Widget _album(FolderAlbum a) {
    final items = folders.items(a);
    final scheme = Theme.of(context).colorScheme;
    final current = items.any((m) => m.id == player.current?.id) && player.isPlaying;
    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(
          tooltip: 'Changer la pochette',
          icon: const Icon(Icons.image_search),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CoverPickerPage(album: a))),
        ),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([albumFacts, listening]),
        builder: (context, _) {
          final year = albumFacts.get(a.artist, a.title)?.year;
          final detail = [a.genre ?? '', year ?? ''].where((s) => s.isNotEmpty).join(' · ');
          final listened = listening.listened(a.title, a.artist);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(children: [
                const SizedBox(height: 4),
                Center(
                  child: Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 12)),
                    ]),
                    child: Art(url: a.cover, label: a.title, size: 240, radius: 16, icon: Icons.album),
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(a.title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                ),
                if (a.artist.isNotEmpty)
                  Text(a.artist, textAlign: TextAlign.center, style: TextStyle(fontSize: 18, color: scheme.primary)),
                if (detail.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(detail.toUpperCase(),
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: scheme.onSurfaceVariant)),
                  ),
                const SizedBox(height: 12),
                Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
                  _chip(context, Icons.queue_music, '${items.length} titre${items.length > 1 ? 's' : ''}'),
                  _chip(context, Icons.graphic_eq, _formats(a)),
                  if (listened >= 60) _chip(context, Icons.headphones, 'Écouté ${ListeningStats.hours(listened)}'),
                ]),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(children: [
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(shape: const StadiumBorder(), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          onPressed: () => player.playQueue(items),
                          icon: Icon(current ? Icons.graphic_eq : Icons.play_arrow_rounded),
                          label: Text(current ? 'En cours' : 'Lecture'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(shape: const StadiumBorder(), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          onPressed: () => player.playQueue([...items]..shuffle()),
                          icon: const Icon(Icons.shuffle),
                          label: const Text('Aléatoire'),
                        ),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < items.length; i++)
                  ListTile(
                    leading: SizedBox(width: 28, child: Text('${i + 1}', textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant))),
                    title: Text(items[i].title,
                        style: TextStyle(color: player.current?.id == items[i].id ? scheme.primary : null)),
                    trailing: player.current?.id == items[i].id && player.isPlaying ? Icon(Icons.graphic_eq, color: scheme.primary) : null,
                    onTap: () => player.playQueue(items, i),
                  ),
                CreditsSection(artist: a.artist, title: a.title),
                const SizedBox(height: 32),
              ]),
            ),
          );
        },
      ),
    );
  }

  /// Formats présents dans l'album, d'après les fichiers : « FLAC », « MP3 et FLAC »…
  String _formats(FolderAlbum a) {
    final set = <String>{};
    for (final t in a.tracks) {
      final e = t.split('?').first.split('.').last.toUpperCase();
      set.add(e == 'M4A' ? 'AAC' : e);
    }
    final l = set.toList()..sort();
    final lossless = l.every((e) => const ['FLAC', 'WAV', 'AIFF', 'AIF', 'ALAC'].contains(e));
    return '${l.join(' et ')}${lossless ? ' · sans perte' : ''}';
  }

  Widget _chip(BuildContext context, IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      );
}

/// Vignette d'un dossier : la pochette s'il s'agit d'un album, sinon une couleur et le nom.
class FolderTile extends StatelessWidget {
  const FolderTile({super.key, required this.path});
  final String path;

  @override
  Widget build(BuildContext context) {
    final name = FolderLibrary.nameOf(path);
    final cover = folders.cover(path);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FolderPage(path: path))),
      child: LayoutBuilder(builder: (context, box) {
        final side = box.maxWidth;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          cover == null ? GenreArt(name: name, side: side) : Art(url: cover, label: name, size: side, radius: 12),
          const SizedBox(height: 5),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ]);
      }),
    );
  }
}

class FoldersManagePage extends StatelessWidget {
  const FoldersManagePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes dossiers')),
      body: ListenableBuilder(
        listenable: folders,
        builder: (context, _) => ListView(children: [
          for (final r in folders.roots)
            ListTile(
              leading: Icon(FolderLibrary.isRemote(r) ? Icons.cloud_outlined : Icons.folder),
              title: Text(FolderLibrary.nameOf(r)),
              subtitle: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(tooltip: 'Retirer', icon: const Icon(Icons.delete_outline), onPressed: () => folders.remove(r)),
            ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Retirer un dossier ne supprime aucun fichier : Player arrête simplement de le lire.'),
          ),
        ]),
      ),
    );
  }
}
