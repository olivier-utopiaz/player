// Albums tab: "My folders", browsed folder by folder (Genre › Artist › Album), with no waiting.

import 'package:flutter/material.dart';

import 'audio_quality.dart';
import 'crate_page.dart';
import 'folders.dart';
import 'genre_art.dart';
import 'l10n/l10n.dart';
import 'music_info.dart';
import 'music_sources.dart';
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
      listenable: Listenable.merge([folders, subsonic, crateSettings]),
      builder: (context, _) {
        if (folders.roots.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: Text(tr.albums), actions: const [SettingsButton()]),
            body: EmptyState(
              icon: Icons.create_new_folder_outlined,
              title: tr.addMusicFolder,
              text: addMusicFolderHelp(),
              actions: [
                FilledButton.icon(onPressed: () => _pick(context), icon: const Icon(Icons.folder_open), label: Text(tr.chooseFolder)),
                OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage())),
                    icon: const Icon(Icons.cloud_outlined),
                    label: Text(tr.connectNextcloud)),
                OutlinedButton.icon(
                    onPressed: () => openSubsonic(context),
                    icon: const Icon(Icons.library_music_outlined),
                    label: Text(subsonic.isConfigured ? subsonic.displayName : tr.bandcampOrSubsonic)),
                TextButton(onPressed: () => openMusicSources(context), child: Text(tr.otherCloudsQuestion)),
              ],
            ),
          );
        }
        if (crateSettings.shown && crateAvailable(context)) return const FolderCrate();
        if (folders.roots.length == 1) return FolderPage(path: folders.roots.first, isRoot: true);
        return Scaffold(
          appBar: AppBar(title: Text(tr.albums), actions: [if (crateAvailable(context)) const CrateButton(), ...actions(context)]),
          body: Column(children: [
            if (crateAvailable(context) && !crateSettings.invited) const CrateInvitation(),
            Expanded(
              child: GridView.extent(
                maxCrossAxisExtent: 130,
                padding: const EdgeInsets.all(16),
                mainAxisSpacing: 16,
                crossAxisSpacing: 14,
                childAspectRatio: 0.78,
                children: [for (final r in folders.roots) FolderTile(path: r, isRoot: true)],
              ),
            ),
          ]),
        );
      },
    );
  }

  /// Bandcamp or Subsonic server: the collection if signed in, otherwise the sign-in screen.
  static void openSubsonic(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => subsonic.isConfigured ? const SubsonicLibraryPage() : const SubsonicConnectPage()));

  /// Albums bar buttons: the Bandcamp collection (once signed in) and the menu.
  static List<Widget> actions(BuildContext context) => [
        if (subsonic.isConfigured)
          // Beside the button of the record crate, a phone only has room for the icon.
          crateAvailable(context)
              ? IconButton(tooltip: subsonic.displayName, icon: const Icon(Icons.library_music_outlined), onPressed: () => openSubsonic(context))
              : TextButton.icon(
                  onPressed: () => openSubsonic(context),
                  icon: const Icon(Icons.library_music_outlined, size: 20),
                  label: Text(subsonic.displayName),
                ),
        _menu(context),
        const SettingsButton(),
      ];

  static Widget _menu(BuildContext context) => PopupMenuButton<String>(
        onSelected: (v) async {
          if (v == 'add') {
            final error = await folders.pick();
            if (error != null && context.mounted) snack(context, error);
          } else if (v == 'remove') {
            // Several folders: the list of sources, to pick the one to remove.
            if (!context.mounted || folders.roots.isEmpty) return;
            folders.roots.length == 1 ? await confirmRemoveFolder(context, folders.roots.first) : openMusicSources(context);
          } else if (v == 'nextcloud') {
            if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage()));
          } else if (v == 'subsonic') {
            if (context.mounted) openSubsonic(context);
          } else if (v == 'sources') {
            if (context.mounted) openMusicSources(context);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'add', child: Text(tr.addFolder)),
          PopupMenuItem(value: 'remove', child: Text(tr.removeFolder)),
          PopupMenuItem(value: 'nextcloud', child: Text(tr.addNextcloud)),
          PopupMenuItem(value: 'subsonic', child: Text(tr.bandcampOrSubsonic)),
          const PopupMenuDivider(),
          PopupMenuItem(value: 'sources', child: Text(tr.musicSources)),
        ],
      );
}

/// A folder: its subfolders as thumbnails, or the album if it contains tracks.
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
        final title = widget.isRoot ? tr.albums : FolderLibrary.nameOf(widget.path);
        if (entries == null) {
          // The menu stays reachable: a server that does not answer can still be removed.
          return Scaffold(
              appBar: AppBar(title: Text(title), actions: widget.isRoot ? AlbumsPage.actions(context) : null),
              body: const Center(child: CircularProgressIndicator()));
        }
        if (entries.any((e) => e.isAudio)) return _album(folders.album(widget.path, entries));
        final dirs = entries.where((e) => e.isDir).toList();
        // The crate needs records.
        final crate = widget.isRoot && dirs.isNotEmpty && crateAvailable(context);
        return Scaffold(
          appBar: AppBar(title: Text(title), actions: widget.isRoot ? [if (crate) const CrateButton(), ...AlbumsPage.actions(context)] : null),
          body: Column(children: [
            if (crate && !crateSettings.invited) const CrateInvitation(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => folders.list(widget.path, refresh: true),
                child: dirs.isEmpty
                    ? ListView(children: [Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(tr.emptyFolder)))])
                    : GridView.extent(
                        maxCrossAxisExtent: 130,
                        padding: const EdgeInsets.all(16),
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 14,
                        childAspectRatio: 0.78,
                        children: [for (final d in dirs) FolderTile(path: FolderLibrary.join(widget.path, d.name))],
                      ),
              ),
            ),
          ]),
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
        TextButton.icon(
          icon: const Icon(Icons.image_search, size: 20),
          label: Text(tr.changeCover),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CoverPickerPage(album: a))),
        ),
        // A chosen folder that holds tracks itself: same menu as the other folders
        // (without the Bandcamp button, which the menu has too: no room for it on a phone).
        if (widget.isRoot) ...[AlbumsPage._menu(context), const SettingsButton()] else const SizedBox(width: 8),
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
                    child: EditableArt(
                      tooltip: tr.changeCover,
                      onEdit: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CoverPickerPage(album: a))),
                      child: Art(url: a.cover, label: a.title, size: 240, radius: 16, icon: Icons.album),
                    ),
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
                  _chip(context, Icons.queue_music, tr.trackCount(items.length)),
                  // Format, then the real quality read from the first track (local folders).
                  FutureBuilder<AudioTech?>(
                    future: _tech(a),
                    builder: (context, snap) {
                      final q = snap.data;
                      if (q == null || q.isEmpty) return _chip(context, Icons.graphic_eq, _formats(a));
                      final badge = q.isHiRes ? tr.hiResBadge : (q.isLossless ? tr.losslessBadge : null);
                      return _chip(context, q.isHiRes ? Icons.high_quality : Icons.graphic_eq, [if (badge != null) badge, q.label].join(' · '));
                    },
                  ),
                  if (listened >= 60) _chip(context, Icons.headphones, tr.listenedFor(ListeningStats.hours(listened))),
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
                          label: Text(current ? tr.nowPlaying : tr.play),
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
                          label: Text(tr.shuffle),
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

  /// Formats present in the album, based on the files: "FLAC", "MP3 et FLAC"…
  static final _techs = <String, Future<AudioTech?>>{};

  /// Quality of the album's first track, read once per album.
  static Future<AudioTech?> _tech(FolderAlbum a) {
    if (a.tracks.isEmpty || FolderLibrary.isRemote(a.tracks.first)) return Future.value(null);
    return _techs.putIfAbsent(a.path, () => AudioQuality.fileTech(a.tracks.first, null));
  }

  String _formats(FolderAlbum a) {
    final set = <String>{};
    for (final t in a.tracks) {
      final e = t.split('?').first.split('.').last.toUpperCase();
      set.add(e == 'M4A' ? 'AAC' : e);
    }
    final l = set.toList()..sort();
    final lossless = l.every((e) => const ['FLAC', 'WAV', 'AIFF', 'AIF', 'ALAC'].contains(e));
    final formats = l.length < 2 ? l.join() : tr.listAnd(l.sublist(0, l.length - 1).join(', '), l.last);
    return '$formats${lossless ? tr.lossless : ''}';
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

/// Folder thumbnail: the cover if it is an album, otherwise a color and the name.
class FolderTile extends StatelessWidget {
  const FolderTile({super.key, required this.path, this.isRoot = false});
  final String path;

  /// A folder chosen by the user, which can be removed, rather than one of its subfolders.
  final bool isRoot;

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
          EditableArt(
            tooltip: tr.changeCover,
            onEdit: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CoverPickerPage(album: FolderAlbum(path: path, title: name, artist: '', tracks: const [])))),
            actions: [
              (Icons.open_in_new, tr.open, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FolderPage(path: path)))),
              if (isRoot) (Icons.delete_outline, tr.remove, () => confirmRemoveFolder(context, path)),
            ],
            child: cover == null ? GenreArt(name: name, side: side) : Art(url: cover, label: name, size: side, radius: 12),
          ),
          const SizedBox(height: 5),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ]);
      }),
    );
  }
}
