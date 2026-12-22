// The record crate as a screen: when it is offered, its button, the invitation that makes it known,
// the guide shown the first time, and the crate of the music folders.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'album_crate.dart';
import 'albums_page.dart' show AlbumsPage, FolderPage;
import 'design.dart';
import 'folders.dart';
import 'l10n/l10n.dart';
import 'stores.dart';
import 'themes.dart';
import 'ui.dart';

final crateSettings = CrateSettings();

/// Choices about the crate, kept between launches.
class CrateSettings extends ChangeNotifier {
  bool get shown => prefs.getString('albums-display') == 'crate';

  /// The crate was opened once, or its invitation closed.
  bool get invited => prefs.getBool('crate-invited') ?? false;
  bool get guideSeen => prefs.getBool('crate-guide-seen') ?? false;

  /// Genre of the music folders' crate (null: every genre).
  String? get genre => prefs.getString('crate-genre');

  void show(bool crate) {
    prefs.setString('albums-display', crate ? 'crate' : 'grid');
    closeInvitation();
  }

  void closeInvitation() {
    prefs.setBool('crate-invited', true);
    notifyListeners();
  }

  void rememberGuide() => prefs.setBool('crate-guide-seen', true);

  void setGenre(String? genre) {
    genre == null ? prefs.remove('crate-genre') : prefs.setString('crate-genre', genre);
    notifyListeners();
  }
}

/// Android phones held upright: the picture of the room is too narrow for a tablet or a computer.
bool crateAvailable(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return defaultTargetPlatform == TargetPlatform.android && size.width < 600 && size.height > size.width * 1.2;
}

/// Button of the app bar that goes from the grid to the crate, and back. With its name: an icon alone goes unnoticed.
class CrateButton extends StatelessWidget {
  const CrateButton({super.key});

  @override
  Widget build(BuildContext context) {
    final shown = crateSettings.shown;
    return Tooltip(
      message: shown ? tr.showAsGrid : tr.showAsRecords,
      child: TextButton.icon(
        onPressed: () => crateSettings.show(!shown),
        icon: Icon(shown ? Icons.grid_view_rounded : Icons.album_rounded, size: 20),
        label: Text(shown ? tr.grid : tr.records),
      ),
    );
  }
}

/// Screen of the crate: the scene goes up behind the app bar.
class CratePage extends StatefulWidget {
  const CratePage({super.key, required this.title, required this.albums, this.genres, this.message, this.actions = const []});
  final String title;
  final List<CrateAlbum> albums;

  /// Row of genres, under the app bar.
  final Widget? genres;

  /// Shown when the crate is empty (null: still looking for albums).
  final String? message;
  final List<Widget> actions;

  @override
  State<CratePage> createState() => _CratePageState();
}

class _CratePageState extends State<CratePage> {
  @override
  void initState() {
    super.initState();
    if (crateSettings.guideSeen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The page under this one may have just shown it.
      if (mounted && !crateSettings.guideSeen && (ModalRoute.of(context)?.isCurrent ?? true)) _guide();
    });
  }

  void _guide() {
    crateSettings.rememberGuide();
    showDialog<void>(context: context, builder: (_) => const _CrateGuide());
  }

  @override
  Widget build(BuildContext context) {
    final bar = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final top = bar + (widget.genres == null ? 0 : 56);
    // Always in the dark: the room is.
    final base = Theme.of(context);
    final scheme = PlayerDesign.scheme(Brightness.dark, themeSettings.accentFor(Brightness.dark));
    return Theme(
      data: ThemeData(colorScheme: scheme, useMaterial3: true, fontFamily: base.textTheme.bodyMedium?.fontFamily,
          textButtonTheme: const TextButtonThemeData(style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(Colors.white)))),
      child: Scaffold(
        backgroundColor: const Color(0xFF0D0805),
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: Text(widget.title),
          centerTitle: false,
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          scrolledUnderElevation: 0,
          titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(color: Colors.white),
          systemOverlayStyle: SystemUiOverlayStyle.light,
          actions: [
            IconButton(tooltip: tr.recordCrateHelp, icon: const Icon(Icons.help_outline_rounded), onPressed: _guide),
            const CrateButton(),
            ...widget.actions,
          ],
        ),
        body: Stack(fit: StackFit.expand, children: [
          AlbumCrate(albums: widget.albums, top: top),
          if (widget.genres != null) Positioned(top: bar, left: 0, right: 0, child: widget.genres!),
          if (widget.albums.isEmpty)
            Center(
              child: Container(
                margin: const EdgeInsets.all(32),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(16)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.message == null) const Padding(padding: EdgeInsets.only(bottom: 14), child: CircularProgressIndicator(color: Colors.white)),
                  Text(widget.message ?? tr.lookingForAlbums, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

// MARK: Music folders

/// Folders are sorted by genre, then artist: one crate per genre, or everything in the same one.
class FolderCrate extends StatefulWidget {
  const FolderCrate({super.key});

  @override
  State<FolderCrate> createState() => _FolderCrateState();
}

class _FolderCrateState extends State<FolderCrate> {
  /// Player opens with every tab ready: the folders are read only once this one is looked at.
  bool _seen = false;
  List<FolderAlbum>? _from;
  String? _genre;

  /// The genre shown (null: every genre).
  String? _chosen;
  List<String> _genres = [];
  List<CrateAlbum> _albums = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seen || !Visibility.of(context)) return;
    _seen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => folders.scanAlbums());
  }

  /// The same list as long as nothing changed, so that the crate is not sorted again for nothing.
  void _sort() {
    if (identical(_from, folders.albums) && _genre == crateSettings.genre) return;
    _from = folders.albums;
    _genre = crateSettings.genre;
    _genres = {for (final a in folders.albums) if (a.genre != null) a.genre!}.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    // The genre may be gone since the last time, or be the only one left: no chips then, so nothing may be hidden.
    final chosen = _chosen = _genres.length > 1 && _genres.contains(_genre) ? _genre : null;
    _albums = [
      for (final a in folders.albums)
        if (chosen == null || a.genre == chosen)
          CrateAlbum(
            id: a.path,
            title: a.title,
            artist: a.artist,
            artwork: () => folders.albumCover(a),
            tracks: () async => folders.items(a, cover: folders.albumCover(a)),
            page: () => FolderPage(path: a.path),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (!_seen) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([folders, crateSettings]),
      builder: (context, _) {
        _sort();
        return CratePage(
          title: tr.albums,
          albums: _albums,
          genres: _genres.length < 2 ? null : FilterChips(values: _genres, selected: _chosen, onSelected: crateSettings.setGenre),
          message: folders.scanning ? null : tr.noAlbumsInFolders,
          actions: AlbumsPage.actions(context),
        );
      },
    );
  }
}

// MARK: Making it known

/// Invitation above the grid, until the crate has been opened or the invitation closed.
class CrateInvitation extends StatelessWidget {
  const CrateInvitation({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: scheme.outlineVariant)),
        child: InkWell(
          onTap: () => crateSettings.show(true),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
            child: Row(children: [
              ExcludeSemantics(child: RecordDisc(size: 48, label: ColoredBox(color: scheme.primary))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.newRecordCrate, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(tr.newRecordCrateText, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                ]),
              ),
              IconButton(tooltip: tr.close, icon: const Icon(Icons.close, size: 20), onPressed: crateSettings.closeInvitation),
            ]),
          ),
        ),
      ),
    );
  }
}

/// How to use the crate: shown over it the first time, then from its "?" button.
class _CrateGuide extends StatelessWidget {
  const _CrateGuide();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget row(IconData icon, String title, String detail) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: MergeSemantics(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: scheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  Text(detail, style: TextStyle(color: scheme.onSurfaceVariant)),
                ]),
              ),
            ]),
          ),
        );
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        // Scrolls only when the text is too large for the screen.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(header: true, child: Text(tr.yourRecordCrate, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold))),
            row(Icons.swipe_vertical_rounded, tr.crateFlip, tr.crateFlipText),
            row(Icons.sort_by_alpha_rounded, tr.crateJump, tr.crateJumpText),
            row(Icons.album_rounded, tr.cratePlay, tr.cratePlayText),
            row(Icons.format_list_bulleted_rounded, tr.cratePick, tr.cratePickText),
            row(Icons.grid_view_rounded, tr.crateBack, tr.crateBackText),
            const SizedBox(height: 22),
            SizedBox(height: 48, child: FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr.crateStart))),
          ]),
        ),
      ),
    );
  }
}
