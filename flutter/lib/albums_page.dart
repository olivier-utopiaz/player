// Onglet Albums : « Mes dossiers », parcourus dossier par dossier (Style › Artiste › Album), sans attente.

import 'package:flutter/material.dart';

import 'folders.dart';
import 'nextcloud.dart';
import 'player.dart';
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
      listenable: folders,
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
              ],
            ),
          );
        }
        if (folders.roots.length == 1) return FolderPage(path: folders.roots.first, isRoot: true);
        return Scaffold(
          appBar: AppBar(title: const Text('Albums'), actions: [_menu(context)]),
          body: GridView.extent(
            maxCrossAxisExtent: 180,
            padding: const EdgeInsets.all(16),
            mainAxisSpacing: 16,
            crossAxisSpacing: 14,
            childAspectRatio: 0.8,
            children: [for (final r in folders.roots) FolderTile(path: r)],
          ),
        );
      },
    );
  }

  static Widget _menu(BuildContext context) => PopupMenuButton<String>(
        onSelected: (v) async {
          if (v == 'add') {
            final error = await folders.pick();
            if (error != null && context.mounted) snack(context, error);
          } else if (v == 'nextcloud') {
            if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage()));
          } else if (v == 'manage') {
            if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FoldersManagePage()));
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'add', child: Text('Ajouter un dossier')),
          PopupMenuItem(value: 'nextcloud', child: Text('Ajouter Nextcloud')),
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
      listenable: Listenable.merge([folders, player]),
      builder: (context, _) {
        final entries = folders.cached(widget.path);
        final title = widget.isRoot ? 'Albums' : FolderLibrary.nameOf(widget.path);
        if (entries == null) {
          return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
        }
        if (entries.any((e) => e.isAudio)) return _album(folders.album(widget.path, entries));
        final dirs = entries.where((e) => e.isDir).toList();
        return Scaffold(
          appBar: AppBar(title: Text(title), actions: [if (widget.isRoot) AlbumsPage._menu(context)]),
          body: RefreshIndicator(
            onRefresh: () => folders.list(widget.path, refresh: true),
            child: dirs.isEmpty
                ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Ce dossier ne contient ni morceaux ni sous-dossiers.')))])
                : GridView.extent(
                    maxCrossAxisExtent: 180,
                    padding: const EdgeInsets.all(16),
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.8,
                    children: [for (final d in dirs) FolderTile(path: FolderLibrary.join(widget.path, d.name))],
                  ),
          ),
        );
      },
    );
  }

  Widget _album(FolderAlbum a) {
    final items = folders.items(a);
    return Scaffold(
      appBar: AppBar(title: Text(a.title)),
      body: ListView(children: [
        const SizedBox(height: 8),
        Center(child: Art(url: a.cover, label: a.title, size: 220, radius: 14, icon: Icons.album)),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(a.title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
        ),
        Text([a.artist, a.genre ?? ''].where((s) => s.isNotEmpty).join(' · '), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(children: [
            Expanded(child: FilledButton.icon(onPressed: () => player.playQueue(items), icon: const Icon(Icons.play_arrow), label: const Text('Lecture'))),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => player.playQueue([...items]..shuffle()),
                icon: const Icon(Icons.shuffle),
                label: const Text('Aléatoire'),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < items.length; i++)
          ListTile(
            leading: SizedBox(width: 28, child: Text('${i + 1}', textAlign: TextAlign.center)),
            title: Text(items[i].title,
                style: TextStyle(color: player.current?.id == items[i].id ? Theme.of(context).colorScheme.primary : null)),
            trailing: player.current?.id == items[i].id && player.isPlaying ? const Icon(Icons.graphic_eq) : null,
            onTap: () => player.playQueue(items, i),
          ),
        const SizedBox(height: 24),
      ]),
    );
  }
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
          Art(url: cover, label: name, size: side, radius: 12, icon: cover == null ? Icons.folder : null),
          const SizedBox(height: 6),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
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
