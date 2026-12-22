// Bandcamp and Subsonic screens: sign-in, collection (albums and playlists), album page.
// No purchases in the app: Bandcamp has no purchase API, the button opens the album page.

import 'package:flutter/material.dart';

import 'album_crate.dart';
import 'crate_page.dart';
import 'l10n/l10n.dart';
import 'player.dart';
import 'subsonic.dart';
import 'ui.dart';

// MARK: Connection

class SubsonicConnectPage extends StatefulWidget {
  const SubsonicConnectPage({super.key});

  @override
  State<SubsonicConnectPage> createState() => _SubsonicConnectPageState();
}

class _SubsonicConnectPageState extends State<SubsonicConnectPage> {
  late bool _bandcamp = subsonic.server.isEmpty || subsonic.isBandcamp;
  late final _server = TextEditingController(text: subsonic.isBandcamp ? '' : subsonic.server);
  late final _user = TextEditingController(text: subsonic.username);
  final _password = TextEditingController();
  bool _working = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_user.text.trim().isEmpty || _password.text.isEmpty || (!_bandcamp && _server.text.trim().isEmpty)) {
      setState(() => _error = tr.fillAllFields);
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });
    final error = await subsonic.connect(
      server: _bandcamp ? SubsonicLibrary.bandcampServer : _server.text,
      username: _user.text,
      password: _password.text,
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const SubsonicLibraryPage()));
    } else {
      setState(() {
        _working = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(tr.bandcampAndSubsonic)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: AutofillGroup(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(
                  child: Container(
                    width: 96,
                    height: 96,
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF1DA0C3), Color(0xFF629AA9)])),
                    child: const Icon(Icons.library_music, color: Colors.white, size: 44),
                  ),
                ),
                const SizedBox(height: 20),
                Text(tr.listenToCollection, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(tr.subsonicIntro,
                    textAlign: TextAlign.center, style: muted),
                const SizedBox(height: 20),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text('Bandcamp')),
                    ButtonSegment(value: false, label: Text(tr.otherServer)),
                  ],
                  selected: {_bandcamp},
                  onSelectionChanged: (s) => setState(() => _bandcamp = s.first),
                ),
                const SizedBox(height: 16),
                if (_bandcamp) ...[
                  Text(tr.bandcampHelp,
                      style: muted),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => openLink(SubsonicLibrary.bandcampSettings),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(tr.openBandcampSettings),
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else ...[
                  TextField(
                    controller: _server,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: tr.serverAddress, hintText: 'musique.exemple.fr', border: OutlineInputBorder(), prefixIcon: Icon(Icons.link)),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _user,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.username],
                  decoration: InputDecoration(labelText: tr.login, border: OutlineInputBorder(), prefixIcon: Icon(Icons.person_outline)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: _hidden,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: tr.password,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _hidden ? tr.showPassword : tr.hidePassword,
                      icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _hidden = !_hidden),
                    ),
                  ),
                  onSubmitted: (_) => _connect(),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: scheme.error))),
                const SizedBox(height: 20),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: _working ? null : _connect,
                    child: _working ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr.signIn),
                  ),
                ),
                const SizedBox(height: 12),
                Text(tr.passwordStoredHelp,
                    textAlign: TextAlign.center, style: muted.copyWith(fontSize: 12)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// MARK: Collection

enum _Sort { artist, title, year }

class SubsonicLibraryPage extends StatefulWidget {
  const SubsonicLibraryPage({super.key});

  @override
  State<SubsonicLibraryPage> createState() => _SubsonicLibraryPageState();
}

class _SubsonicLibraryPageState extends State<SubsonicLibraryPage> {
  bool _playlists = false;
  _Sort _sort = _Sort.artist;
  String _filter = '';

  /// The collection for the record crate, made again only when it changes.
  List<SubsonicAlbum>? _crateFrom;
  List<CrateAlbum> _crate = [];

  List<CrateAlbum> get _crateAlbums {
    if (!identical(_crateFrom, subsonic.albums)) {
      _crateFrom = subsonic.albums;
      _crate = [
        for (final a in subsonic.albums)
          CrateAlbum(
            id: a.id,
            title: a.title,
            artist: a.artist,
            artwork: () => subsonic.artworkUrl(a, size: 600),
            tracks: () async => subsonic.items(await subsonic.albumTracks(a)),
            page: () => SubsonicTracksPage.album(a),
          ),
      ];
    }
    return _crate;
  }

  @override
  void initState() {
    super.initState();
    if (subsonic.state == SubsonicState.signedOut || subsonic.state == SubsonicState.failed) subsonic.start();
  }

  List<SubsonicAlbum> get _albums {
    final f = _filter.trim().toLowerCase();
    final list = subsonic.albums.where((a) => f.isEmpty || a.title.toLowerCase().contains(f) || a.artist.toLowerCase().contains(f)).toList();
    switch (_sort) {
      case _Sort.artist:
        break; // already in artist order, as given by the server
      case _Sort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case _Sort.year:
        list.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([subsonic, crateSettings]),
      builder: (context, _) {
        // The crate needs records: without any, the usual screen.
        final crate = crateAvailable(context) && subsonic.state == SubsonicState.ready && subsonic.albums.isNotEmpty;
        final actions = [
          if (subsonic.state == SubsonicState.ready)
            IconButton(tooltip: tr.refresh, icon: const Icon(Icons.refresh), onPressed: subsonic.loading ? null : subsonic.start),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'account') {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SubsonicConnectPage()));
              } else if (v == 'signout') {
                await subsonic.signOut();
                if (context.mounted) Navigator.of(context).pop();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'account', child: Text(tr.editConnection)),
              PopupMenuItem(value: 'signout', child: Text(tr.signOut)),
            ],
          ),
        ];
        if (crate && crateSettings.shown) return CratePage(title: subsonic.displayName, albums: _crateAlbums, actions: actions);
        return Scaffold(
          appBar: AppBar(title: Text(subsonic.displayName), actions: [if (crate) const CrateButton(), ...actions]),
          body: switch (subsonic.state) {
            SubsonicState.signedOut => EmptyState(
                icon: Icons.library_music_outlined,
                title: tr.notConnectedYet,
                text: tr.connectSubsonicHelp,
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const SubsonicConnectPage())),
                    child: Text(tr.signIn),
                  ),
                ],
              ),
            SubsonicState.connecting => const Center(child: CircularProgressIndicator()),
            SubsonicState.failed => EmptyState(
                icon: Icons.cloud_off_outlined,
                title: tr.connectionFailed,
                text: subsonic.error ?? '',
                actions: [
                  FilledButton(onPressed: subsonic.start, child: Text(tr.retry)),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SubsonicConnectPage())),
                    child: Text(tr.editConnection),
                  ),
                ],
              ),
            SubsonicState.ready => _ready(context, crate),
          },
        );
      },
    );
  }

  Widget _ready(BuildContext context, bool crate) {
    final albums = _albums;
    return Column(children: [
      if (crate && !crateSettings.invited) const CrateInvitation(),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(tr.albumsCount(subsonic.albums.length))),
              ButtonSegment(value: true, label: Text(tr.playlistsCount(subsonic.playlists.length))),
            ],
            selected: {_playlists},
            onSelectionChanged: (s) => setState(() => _playlists = s.first),
          ),
          const Spacer(),
          if (!_playlists)
            PopupMenuButton<_Sort>(
              tooltip: tr.sort,
              icon: const Icon(Icons.sort),
              initialValue: _sort,
              onSelected: (s) => setState(() => _sort = s),
              itemBuilder: (_) => [
                PopupMenuItem(value: _Sort.artist, child: Text(tr.byArtist)),
                PopupMenuItem(value: _Sort.title, child: Text(tr.byTitle)),
                PopupMenuItem(value: _Sort.year, child: Text(tr.newest)),
              ],
            ),
        ]),
      ),
      if (!_playlists)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: TextField(
            decoration: InputDecoration(hintText: tr.filterAlbumArtist, prefixIcon: Icon(Icons.search), border: OutlineInputBorder(), isDense: true),
            onChanged: (v) => setState(() => _filter = v),
          ),
        ),
      if (subsonic.loading) const LinearProgressIndicator(minHeight: 2),
      Expanded(
        child: _playlists
            ? _playlistList(context)
            : albums.isEmpty && !subsonic.loading
                ? Center(child: Text(_filter.isEmpty ? tr.noAlbumsInCollection : tr.noAlbumMatches))
                : GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 160, mainAxisSpacing: 16, crossAxisSpacing: 14, childAspectRatio: 0.74),
                    itemCount: albums.length,
                    itemBuilder: (context, i) => _AlbumTile(album: albums[i]),
                  ),
      ),
    ]);
  }

  Widget _playlistList(BuildContext context) {
    if (subsonic.playlists.isEmpty) return Center(child: Text(tr.noPlaylists));
    return ListView(children: [
      for (final p in subsonic.playlists)
        ListTile(
          leading: Art(url: p.coverArt == null ? null : subsonic.coverUrl(p.coverArt!, size: 120), label: p.name, size: 48, radius: 8, icon: Icons.queue_music),
          title: Text(p.name),
          subtitle: Text(tr.trackCount(p.songCount)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SubsonicTracksPage.playlist(p))),
        ),
    ]);
  }
}

class _AlbumTile extends StatelessWidget {
  const _AlbumTile({required this.album});
  final SubsonicAlbum album;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SubsonicTracksPage.album(album))),
        child: LayoutBuilder(builder: (context, box) {
          final side = box.maxWidth;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Art(url: subsonic.artworkUrl(album), label: album.title, size: side, radius: 12, icon: Icons.album),
            const SizedBox(height: 5),
            Text(album.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text(album.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]);
        }),
      );
}

// MARK: Album or playlist

class SubsonicTracksPage extends StatefulWidget {
  const SubsonicTracksPage.album(SubsonicAlbum this.album, {super.key}) : playlist = null;
  const SubsonicTracksPage.playlist(SubsonicPlaylist this.playlist, {super.key}) : album = null;

  final SubsonicAlbum? album;
  final SubsonicPlaylist? playlist;

  @override
  State<SubsonicTracksPage> createState() => _SubsonicTracksPageState();
}

class _SubsonicTracksPageState extends State<SubsonicTracksPage> {
  List<Media>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = widget.album, p = widget.playlist;
    final tracks = a != null ? await subsonic.albumTracks(a) : await subsonic.playlistTracks(p!);
    if (mounted) setState(() => _items = subsonic.items(tracks));
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.album, p = widget.playlist;
    final title = a?.title ?? p!.name;
    final artist = a?.artist ?? '';
    final cover = a != null ? subsonic.artworkUrl(a, size: 600) : (p!.coverArt == null ? null : subsonic.coverUrl(p.coverArt!, size: 600));
    final scheme = Theme.of(context).colorScheme;
    final items = _items;
    return Scaffold(
      appBar: AppBar(actions: [
        if (a != null && subsonic.isBandcamp)
          TextButton.icon(
            onPressed: () => openLink(SubsonicLibrary.bandcampPage(a.artist, a.title)),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Bandcamp'),
          ),
      ]),
      body: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final current = items != null && items.any((m) => m.id == player.current?.id) && player.isPlaying;
          final detail = [a?.genre ?? '', a?.year?.toString() ?? ''].where((s) => s.isNotEmpty).join(' · ');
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
                    child: Art(url: cover, label: title, size: 240, radius: 16, icon: a != null ? Icons.album : Icons.queue_music),
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                ),
                if (artist.isNotEmpty) Text(artist, textAlign: TextAlign.center, style: TextStyle(fontSize: 18, color: scheme.primary)),
                if (detail.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(detail.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: scheme.onSurfaceVariant)),
                  ),
                const SizedBox(height: 16),
                if (items == null)
                  const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                else if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(children: [
                      Text(tr.cantLoadTracks, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () {
                          setState(() => _items = null);
                          _load();
                        },
                        child: Text(tr.retry),
                      ),
                    ]),
                  )
                else ...[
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
                      title: Text(items[i].title, style: TextStyle(color: player.current?.id == items[i].id ? scheme.primary : null)),
                      subtitle: a == null ? Text(items[i].subtitle, maxLines: 1, overflow: TextOverflow.ellipsis) : null,
                      trailing: player.current?.id == items[i].id && player.isPlaying
                          ? Icon(Icons.graphic_eq, color: scheme.primary)
                          : (items[i].duration == null ? null : Text(formatTrackDuration(items[i].duration!), style: TextStyle(color: scheme.onSurfaceVariant))),
                      onTap: () => player.playQueue(items, i),
                    ),
                ],
                const SizedBox(height: 32),
              ]),
            ),
          );
        },
      ),
    );
  }
}

/// Duration of a track: "3:07".
String formatTrackDuration(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
