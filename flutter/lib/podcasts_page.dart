// Podcasts tab, in the spirit of the Podcasts app: Resume, played or unplayed episodes,
// remaining time, new episodes, topics.

import 'package:flutter/material.dart';

import 'l10n/l10n.dart';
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
    if (mounted) snack(context, tr.importedPodcasts(n));
  }

  void _search() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PodcastSearchPage()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr.podcasts), actions: [
        IconButton(tooltip: tr.importOpml, icon: const Icon(Icons.file_download_outlined), onPressed: _import),
        IconButton(tooltip: tr.searchPodcast, icon: const Icon(Icons.add), onPressed: _search),
        const SettingsButton(),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([podcasts, player, progressSignal]),
        builder: (context, _) {
          if (podcasts.list.isEmpty) {
            return EmptyState(
              icon: Icons.mic,
              title: tr.noPodcastsYet,
              text: tr.noPodcastsHelp,
              actions: [
                FilledButton.icon(onPressed: _search, icon: const Icon(Icons.search), label: Text(tr.searchPodcast)),
                OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.file_download_outlined), label: Text(tr.importOpml)),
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
                SectionHeader(tr.resume),
                SizedBox(
                  height: 250,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                    for (final e in resume) Padding(padding: const EdgeInsets.only(right: 14), child: ResumeCard(e)),
                  ]),
                ),
              ],
              SectionHeader(tr.myPodcasts),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 14, runSpacing: 14, children: [for (final p in shown) ShowTile(p)]),
              ),
              SectionHeader(tr.newEpisodes),
              if (podcasts.loading && unplayed.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              if (!podcasts.loading && unplayed.isEmpty)
                Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text(tr.upToDate)),
              for (final e in unplayed) EpisodeTile(e, showPodcast: true),
              const SizedBox(height: 24),
            ]),
          );
        },
      ),
    );
  }
}

/// Podcast cover, with the number of recent episodes not yet played.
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            EditableArt(
              tooltip: tr.changeCover,
              onEdit: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastCoverPage(podcast: podcast))),
              actions: [
                (Icons.open_in_new, tr.open, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PodcastPage(feedUrl: podcast.feedUrl)))),
              ],
              child: Art(url: podcast.artwork, label: podcast.title, size: 110, radius: 12, icon: Icons.mic),
            ),
            if (unplayed > 0)
              Positioned(
                left: 6,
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

/// "Resume" card: cover, title, remaining time.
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
            Text('▶ ${tr.timeLeft(shortDuration(remaining))}',
                style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

/// An episode, as in the Podcasts app: date, title, summary, and a button that says how much time is left.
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
      pillText = tr.nowPlaying;
      pillIcon = const Icon(Icons.pause, size: 16);
    } else if (remaining != null && !played) {
      pillText = tr.timeLeft(shortDuration(remaining));
      pillIcon = SizedBox(width: 12, height: 12, child: CircularProgressIndicator(value: EpisodeProgress.fraction(id) ?? 0, strokeWidth: 2.5));
    } else if (played) {
      pillText = tr.played;
      pillIcon = const Icon(Icons.check, size: 16);
    } else {
      pillText = episode.duration == null ? tr.listen : shortDuration(episode.duration!);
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
                tooltip: tr.options,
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
                    PopupMenuItem(value: 'download', child: Text(tr.downloadOffline)),
                  if (downloads.isDownloaded(id)) PopupMenuItem(value: 'remove', child: Text(tr.removeFromDevice)),
                  if (!played) PopupMenuItem(value: 'played', child: Text(tr.markAsPlayed)),
                  if (played || remaining != null) PopupMenuItem(value: 'unplayed', child: Text(tr.markAsUnplayed)),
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
      builder: (context) => SimpleDialog(title: Text(tr.theme), children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: TextField(
            controller: custom,
            decoration: InputDecoration(hintText: tr.newTheme),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
        ),
        for (final t in choices)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, t),
            child: Row(children: [Expanded(child: Text(trData(t))), if (podcasts.theme(p) == t) const Icon(Icons.check, size: 18)]),
          ),
        if (podcasts.themeOverrides.containsKey(p.feedUrl))
          SimpleDialogOption(onPressed: () => Navigator.pop(context, ''), child: Text(tr.feedTheme)),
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
        if (p == null) return Scaffold(appBar: AppBar(), body: Center(child: Text(tr.podcastNotFound)));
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
                    title: Text(tr.unsubscribeQuestion(p.title)),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr.cancel)),
                      FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr.unsubscribe)),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  podcasts.unsubscribe(p);
                  Navigator.pop(context);
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(value: 'auto', checked: podcasts.autoDownload.contains(p.feedUrl), child: Text(tr.autoDownloadNew)),
                CheckedPopupMenuItem(value: 'alerts', checked: !podcasts.muted.contains(p.feedUrl), child: Text(tr.alertNewEpisodes)),
                const PopupMenuDivider(),
                PopupMenuItem(value: 'theme', child: Text(tr.changeTheme)),
                PopupMenuItem(value: 'cover', child: Text(tr.changeCover)),
                PopupMenuItem(value: 'all', child: Text(tr.markAllPlayed)),
                PopupMenuItem(value: 'unsubscribe', child: Text(tr.unsubscribe)),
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
              ActionChip(avatar: const Icon(Icons.sell_outlined, size: 16), label: Text(trData(podcasts.theme(p))), onPressed: () => _chooseTheme(p)),
              const SizedBox(height: 8),
              if (next != null)
                FilledButton.icon(
                  onPressed: () => player.playEpisode(next),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(EpisodeProgress.isInProgress(next.audioUrl) ? tr.resume : tr.playLatest),
                ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: [ButtonSegment(value: false, label: Text(tr.all)), ButtonSegment(value: true, label: Text(tr.unplayed))],
                selected: {_onlyUnplayed},
                onSelectionChanged: (s) => setState(() => _onlyUnplayed = s.first),
              ),
            ]),
            if (!p.loaded) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (p.loaded && episodes.isEmpty) Padding(padding: EdgeInsets.all(24), child: Center(child: Text(tr.allPlayed))),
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
      appBar: AppBar(title: Text(tr.searchPodcast)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SearchBar(
            controller: _query,
            hintText: tr.podcastSearchHint,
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
                            ? OutlinedButton(onPressed: null, child: Text(tr.subscribed))
                            : FilledButton.tonal(
                                onPressed: () => podcasts.subscribe(r.title, r.feedUrl, r.artwork),
                                child: Text(tr.subscribe)),
                      );
                    },
                  ),
                ),
        ),
      ]),
    );
  }
}
