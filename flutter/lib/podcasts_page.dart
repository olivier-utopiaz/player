// Onglet Podcasts, dans l'esprit de l'app Podcasts : Reprendre, épisodes écoutés ou non,
// temps restant, nouveaux épisodes, thématiques.

import 'package:flutter/material.dart';

import 'models.dart';
import 'music_info.dart' show PodcastCoverPage;
import 'offline.dart';
import 'player.dart';
import 'stores.dart';
import 'ui.dart';

class PodcastsPage extends StatefulWidget {
  const PodcastsPage({super.key});

  @override
  State<PodcastsPage> createState() => _PodcastsPageState();
}

class _PodcastsPageState extends State<PodcastsPage> {
  String? _theme;

  Future<void> _import() async {
    final paths = await pickFiles();
    if (paths.isEmpty) return;
    final n = await podcasts.importOpml(paths);
    if (mounted) snack(context, n == 0 ? 'Aucun nouveau podcast dans ce fichier.' : n == 1 ? '1 podcast importé.' : '$n podcasts importés.');
  }

  void _search() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PodcastSearchPage()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Podcasts'), actions: [
        IconButton(tooltip: 'Importer un fichier OPML', icon: const Icon(Icons.file_download_outlined), onPressed: _import),
        IconButton(tooltip: 'Chercher un podcast', icon: const Icon(Icons.add), onPressed: _search),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([podcasts, player, progressSignal]),
        builder: (context, _) {
          if (podcasts.list.isEmpty) {
            return EmptyState(
              icon: Icons.mic,
              title: "Aucun podcast pour l'instant",
              text: "Cherche un podcast dans l'annuaire d'Apple Podcasts, ou importe tes abonnements depuis Player Mac ou une autre app (fichier .opml).",
              actions: [
                FilledButton.icon(onPressed: _search, icon: const Icon(Icons.search), label: const Text('Chercher un podcast')),
                OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.file_download_outlined), label: const Text('Importer un fichier OPML')),
              ],
            );
          }
          final themes = podcasts.themes;
          final shown = _theme == null ? podcasts.list : podcasts.list.where((p) => podcasts.theme(p) == _theme).toList();
          final resume = [for (final p in shown) ...p.episodes.take(30).where((e) => EpisodeProgress.isInProgress(e.audioUrl))]
            ..sort((a, b) => (b.date ?? DateTime(1970)).compareTo(a.date ?? DateTime(1970)));
          final fresh = [for (final p in shown) ...p.episodes.take(5)]
            ..sort((a, b) => (b.date ?? DateTime(1970)).compareTo(a.date ?? DateTime(1970)));
          final unplayed = fresh.where((e) => !EpisodeProgress.isPlayed(e.audioUrl) && !EpisodeProgress.isInProgress(e.audioUrl)).take(40).toList();
          return RefreshIndicator(
            onRefresh: podcasts.refresh,
            child: ListView(children: [
              if (themes.length > 1) Padding(padding: const EdgeInsets.only(top: 4), child: FilterChips(values: themes, selected: _theme, onSelected: (t) => setState(() => _theme = t))),
              if (resume.isNotEmpty) ...[
                const SectionHeader('Reprendre'),
                SizedBox(
                  height: 250,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                    for (final e in resume) Padding(padding: const EdgeInsets.only(right: 14), child: ResumeCard(e)),
                  ]),
                ),
              ],
              const SectionHeader('Mes podcasts'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 14, runSpacing: 14, children: [for (final p in shown) ShowTile(p)]),
              ),
              const SectionHeader('Nouveaux épisodes'),
              if (podcasts.loading && unplayed.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              if (!podcasts.loading && unplayed.isEmpty)
                const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('Tu es à jour : aucun nouvel épisode à écouter.')),
              for (final e in unplayed) EpisodeTile(e, showPodcast: true),
              const SizedBox(height: 24),
            ]),
          );
        },
      ),
    );
  }
}

/// Pochette d'un podcast, avec le nombre d'épisodes récents pas encore écoutés.
class ShowTile extends StatelessWidget {
  const ShowTile(this.podcast, {super.key});
  final Podcast podcast;

  @override
  Widget build(BuildContext context) {
    final limit = DateTime.now().subtract(const Duration(days: 30));
    final unplayed = podcast.episodes.where((e) => (e.date ?? DateTime(1970)).isAfter(limit) && !EpisodeProgress.isPlayed(e.audioUrl)).length;
    return SizedBox(
      width: 110,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastPage(feedUrl: podcast.feedUrl))),
        onLongPress: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastCoverPage(podcast: podcast))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            Art(url: podcast.artwork, label: podcast.title, size: 110, radius: 12, icon: Icons.mic),
            if (unplayed > 0)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(10)),
                  child: Text(unplayed > 99 ? '99+' : '$unplayed',
                      style: TextStyle(color: Theme.of(context).colorScheme.onPrimary, fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          Text(podcast.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }
}

/// Carte « Reprendre » : pochette, titre, temps restant.
class ResumeCard extends StatelessWidget {
  const ResumeCard(this.episode, {super.key});
  final Episode episode;

  @override
  Widget build(BuildContext context) {
    final remaining = EpisodeProgress.remaining(episode.audioUrl);
    return SizedBox(
      width: 150,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => player.playEpisode(episode),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(alignment: Alignment.bottomCenter, children: [
            Art(url: episode.artwork, label: episode.podcastTitle, size: 150, radius: 12, icon: Icons.mic),
            Padding(
              padding: const EdgeInsets.all(8),
              child: LinearProgressIndicator(value: EpisodeProgress.fraction(episode.audioUrl) ?? 0, color: Colors.white, backgroundColor: Colors.white38),
            ),
          ]),
          const SizedBox(height: 6),
          Text(episode.podcastTitle.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          Text(episode.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (remaining != null)
            Text('▶ ${shortDuration(remaining)} restantes',
                style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

/// Un épisode, comme dans l'app Podcasts : date, titre, résumé, et un bouton qui dit combien de temps il reste.
class EpisodeTile extends StatelessWidget {
  const EpisodeTile(this.episode, {super.key, this.showPodcast = false});
  final Episode episode;
  final bool showPodcast;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final id = episode.audioUrl;
    final played = EpisodeProgress.isPlayed(id);
    final current = player.current?.id == id;
    final playing = current && player.isPlaying;
    final remaining = EpisodeProgress.remaining(id);
    final date = episode.date == null ? '' : episodeDate(episode.date!);
    final String pillText;
    final Widget pillIcon;
    if (playing) {
      pillText = 'En cours';
      pillIcon = const Icon(Icons.pause, size: 16);
    } else if (remaining != null && !played) {
      pillText = '${shortDuration(remaining)} restantes';
      pillIcon = SizedBox(width: 12, height: 12, child: CircularProgressIndicator(value: EpisodeProgress.fraction(id) ?? 0, strokeWidth: 2.5));
    } else if (played) {
      pillText = 'Écouté';
      pillIcon = const Icon(Icons.check, size: 16);
    } else {
      pillText = episode.duration == null ? 'Écouter' : shortDuration(episode.duration!);
      pillIcon = const Icon(Icons.play_arrow, size: 16);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (showPodcast) Padding(padding: const EdgeInsets.only(right: 12), child: Art(url: episode.artwork, label: episode.podcastTitle, size: 64, radius: 8, icon: Icons.mic)),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text([date, if (showPodcast) episode.podcastTitle.toUpperCase()].where((s) => s.isNotEmpty).join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(episode.title, maxLines: 3, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: played ? scheme.onSurfaceVariant : null)),
            if (episode.summary.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(episode.summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
              ),
            const SizedBox(height: 8),
            Row(children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: () => playing ? player.pause() : (current ? player.toggle() : player.playEpisode(episode)),
                icon: pillIcon,
                label: Text(pillText, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: downloads,
                builder: (context, _) => downloads.isDownloading(id)
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, value: downloads.progress[id]))
                    : downloads.isDownloaded(id)
                        ? Icon(Icons.download_done, size: 18, color: scheme.onSurfaceVariant)
                        : const SizedBox.shrink(),
              ),
              const Spacer(),
              PopupMenuButton<String>(
                tooltip: 'Options',
                icon: const Icon(Icons.more_horiz),
                onSelected: (v) {
                  if (v == 'played') {
                    EpisodeProgress.markPlayed(id);
                  } else if (v == 'download') {
                    downloads.download([Media.episode(episode)]);
                  } else if (v == 'remove') {
                    downloads.remove([id]);
                  } else {
                    EpisodeProgress.markUnplayed(id);
                  }
                },
                itemBuilder: (_) => [
                  if (!downloads.isDownloaded(id) && !downloads.isDownloading(id))
                    const PopupMenuItem(value: 'download', child: Text('Télécharger pour écouter hors ligne')),
                  if (downloads.isDownloaded(id)) const PopupMenuItem(value: 'remove', child: Text("Retirer de l'appareil")),
                  if (!played) const PopupMenuItem(value: 'played', child: Text('Marquer comme écouté')),
                  if (played || remaining != null) const PopupMenuItem(value: 'unplayed', child: Text('Marquer comme non écouté')),
                ],
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class PodcastPage extends StatefulWidget {
  const PodcastPage({super.key, required this.feedUrl});
  final String feedUrl;

  @override
  State<PodcastPage> createState() => _PodcastPageState();
}

class _PodcastPageState extends State<PodcastPage> {
  bool _onlyUnplayed = false;

  Future<void> _chooseTheme(Podcast p) async {
    final choices = [...podcasts.themes.where((t) => t != 'Autres')];
    for (final t in PodcastStore.suggestedThemes) {
      if (!choices.contains(t)) choices.add(t);
    }
    final custom = TextEditingController();
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(title: const Text('Thématique'), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: TextField(
            controller: custom,
            decoration: const InputDecoration(hintText: 'Nouvelle thématique'),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
        ),
        for (final t in choices)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, t),
            child: Row(children: [Expanded(child: Text(t)), if (podcasts.theme(p) == t) const Icon(Icons.check, size: 18)]),
          ),
        if (podcasts.themeOverrides.containsKey(p.feedUrl))
          SimpleDialogOption(onPressed: () => Navigator.pop(context, ''), child: const Text('Revenir à la thématique du flux')),
      ]),
    );
    if (picked != null) podcasts.setTheme(p, picked);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([podcasts, player, progressSignal]),
      builder: (context, _) {
        final p = podcasts.find(widget.feedUrl);
        if (p == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Podcast introuvable.')));
        final episodes = _onlyUnplayed ? p.episodes.where((e) => !EpisodeProgress.isPlayed(e.audioUrl)).toList() : p.episodes;
        final next = p.episodes.where((e) => EpisodeProgress.isInProgress(e.audioUrl)).firstOrNull ??
            p.episodes.where((e) => !EpisodeProgress.isPlayed(e.audioUrl)).firstOrNull;
        return Scaffold(
          appBar: AppBar(actions: [
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'theme') return _chooseTheme(p);
                if (v == 'cover') {
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastCoverPage(podcast: p)));
                  return;
                }
                if (v == 'auto') return podcasts.setAutoDownload(p, !podcasts.autoDownload.contains(p.feedUrl));
                if (v == 'alerts') return podcasts.setAlerts(p, podcasts.muted.contains(p.feedUrl));
                if (v == 'all') return EpisodeProgress.markPlayedMany(p.episodes.map((e) => e.audioUrl));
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
              itemBuilder: (_) => [
                CheckedPopupMenuItem(value: 'auto', checked: podcasts.autoDownload.contains(p.feedUrl), child: const Text('Télécharger les nouveaux épisodes')),
                CheckedPopupMenuItem(value: 'alerts', checked: !podcasts.muted.contains(p.feedUrl), child: const Text("M'avertir des nouveaux épisodes")),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'theme', child: Text('Changer de thématique')),
                const PopupMenuItem(value: 'cover', child: Text('Changer la pochette')),
                const PopupMenuItem(value: 'all', child: Text('Tout marquer comme écouté')),
                const PopupMenuItem(value: 'unsubscribe', child: Text('Se désabonner')),
              ],
            ),
          ]),
          body: ListView(children: [
            Column(children: [
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastCoverPage(podcast: p))),
                child: Art(url: p.artwork, label: p.title, size: 200, radius: 14, icon: Icons.mic),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(p.title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              ),
              if (p.author.isNotEmpty) Text(p.author, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 8),
              ActionChip(avatar: const Icon(Icons.sell_outlined, size: 16), label: Text(podcasts.theme(p)), onPressed: () => _chooseTheme(p)),
              const SizedBox(height: 8),
              if (next != null)
                FilledButton.icon(
                  onPressed: () => player.playEpisode(next),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(EpisodeProgress.isInProgress(next.audioUrl) ? 'Reprendre' : 'Écouter le dernier épisode'),
                ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [ButtonSegment(value: false, label: Text('Tous')), ButtonSegment(value: true, label: Text('Non écoutés'))],
                selected: {_onlyUnplayed},
                onSelectionChanged: (s) => setState(() => _onlyUnplayed = s.first),
              ),
            ]),
            if (!p.loaded) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (p.loaded && episodes.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Tous les épisodes sont écoutés.'))),
            for (final e in episodes) EpisodeTile(e),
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
