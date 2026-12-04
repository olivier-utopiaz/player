// Onglet « Pour toi » : ton année en musique, l'album du matin, le journal des titres
// entendus à la radio, les artistes suivis et les enregistrements.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'history.dart';
import 'models.dart';
import 'player.dart';
import 'recorder.dart';
import 'stats.dart';
import 'stores.dart';
import 'ui.dart';

const _violet = Color(0xFF5C29D9);
const _rose = Color(0xFFED3373);
const _orange = Color(0xFFFF9E33);

Color kindColor(MediaKind k) => switch (k) {
      MediaKind.radio => const Color(0xFFFF455C),
      MediaKind.track => const Color(0xFF8C61FF),
      MediaKind.episode => const Color(0xFFFA9E2E),
    };

String kindLabel(MediaKind k) => switch (k) { MediaKind.radio => 'Radios', MediaKind.track => 'Albums', MediaKind.episode => 'Podcasts' };

class ForYouPage extends StatelessWidget {
  const ForYouPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pour toi'), actions: [
        IconButton(
          tooltip: 'Réglages',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
        ),
      ]),
      body: ListenableBuilder(
        listenable: Listenable.merge([history, listening, player, recorder]),
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StatsPage())),
                child: const YearCard(),
              ),
              if (MorningSource.current() != null) ...[const SizedBox(height: 16), MorningCard(source: MorningSource.current()!)],
              const SizedBox(height: 8),
              _heard(context),
              _followed(context),
              const SizedBox(height: 20),
              _card(
                context,
                leading: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(12)),
                  child: Icon(recorder.isRecording ? Icons.fiber_manual_record : Icons.radio_button_checked, color: Colors.white),
                ),
                title: 'Enregistrements',
                subtitle: recorder.isRecording
                    ? 'Enregistrement en cours'
                    : recorder.recordings.isEmpty
                        ? 'Enregistre ou programme une émission'
                        : '${recorder.recordings.length} émission${recorder.recordings.length > 1 ? 's' : ''}',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecordingsPage())),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _heard(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(context, 'Entendu à la radio',
          history.heard.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const JournalPage()))),
      if (history.heard.isEmpty)
        _empty(context, Icons.queue_music,
            'Les morceaux qui passent sur tes radios s\'inscrivent ici, avec l\'heure et la station. Un geste suffit pour les retrouver dans Spotify ou Apple Music.')
      else
        for (final h in history.heard.take(6)) HeardTile(track: h, dense: true),
    ]);
  }

  Widget _followed(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(context, 'Artistes suivis',
          history.followed.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FollowedPage())),
          action: 'Gérer'),
      if (history.followed.isEmpty)
        _empty(context, Icons.notifications_active_outlined,
            'Touche un titre du journal puis « Suivre l\'artiste » : Player te prévient quand il passe sur une de tes radios favorites de Radio France (FIP, Inter, Mouv\'…), tant que l\'app est ouverte.')
      else
        SizedBox(
          height: 110,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final a in history.followed) Padding(padding: const EdgeInsets.only(right: 14), child: ArtistBubble(name: a)),
          ]),
        ),
    ]);
  }

  static Widget _title(BuildContext context, String text, VoidCallback? onMore, {String action = 'Tout voir'}) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))),
          if (onMore != null) TextButton(onPressed: onMore, child: Text(action)),
        ]),
      );

  static Widget _empty(BuildContext context, IconData icon, String text) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(18)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary, size: 28),
          const SizedBox(width: 14),
          Expanded(child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
        ]),
      );

  static Widget _card(BuildContext context, {required Widget leading, required String title, required String subtitle, required VoidCallback onTap}) =>
      Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              leading,
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  Text(subtitle, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ]),
              ),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
      );
}

/// La carte d'ouverture : heures d'écoute de l'année et un petit graphique par mois.
class YearCard extends StatelessWidget {
  const YearCard({super.key});

  @override
  Widget build(BuildContext context) {
    final total = listening.total(Period.year);
    final buckets = listening.buckets(Period.year);
    final maxH = buckets.fold<double>(0.01, (a, b) => math.max(a, b.total));
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(colors: [_violet, _rose], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: _violet.withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 10))],
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('TON ANNÉE ${DateTime.now().year}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: Colors.white.withValues(alpha: 0.75))),
            const Spacer(),
            Icon(Icons.chevron_right, color: Colors.white.withValues(alpha: 0.7)),
          ]),
          const SizedBox(height: 10),
          Text(total < 60 ? 'À toi de jouer' : ListeningStats.hours(total), style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w900, height: 1.05)),
          Text(total < 60 ? 'Ton temps d\'écoute s\'affichera ici.' : 'd\'écoute, sur ${listening.activeDays(Period.year)} jours',
              style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
          if (total >= 60) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 54,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final b in buckets)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: FractionallySizedBox(
                        heightFactor: math.max(0.04, b.total / maxH),
                        alignment: Alignment.bottomCenter,
                        child: Container(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(3))),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final k in MediaKind.values)
                if (listening.total(Period.year, k) >= 60)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                    child: Text('${kindLabel(k)} ${ListeningStats.hours(listening.total(Period.year, k))}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
            ]),
          ],
        ]),
      ),
    );
  }
}

class ArtistBubble extends StatelessWidget {
  const ArtistBubble({super.key, required this.name, this.size = 76});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = tintFor(name);
    return Column(children: [
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [tint, tint.withValues(alpha: 0.55)])),
        alignment: Alignment.center,
        child: Text(Art.initials(name), style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: size * 0.3)),
      ),
      if (size > 60) ...[
        const SizedBox(height: 6),
        SizedBox(width: 84, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
      ],
    ]);
  }
}

// MARK: Journal

class HeardTile extends StatelessWidget {
  const HeardTile({super.key, required this.track, this.dense = false});
  final HeardTrack track;
  final bool dense;

  String get _time => '${track.date.hour.toString().padLeft(2, '0')}:${track.date.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      contentPadding: dense ? EdgeInsets.zero : null,
      leading: Art(url: track.cover, label: track.artist, size: 50, radius: 8),
      title: Row(children: [
        Flexible(child: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
        if (history.isFollowed(track.artist)) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.notifications, size: 14, color: Colors.orange)),
      ]),
      subtitle: Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(_time, style: TextStyle(fontSize: 12, color: muted, fontFeatures: const [FontFeature.tabularFigures()])),
        SizedBox(width: 90, child: Text(track.station, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: TextStyle(fontSize: 11, color: muted))),
      ]),
      onTap: () => _menu(context),
    );
  }

  void _menu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Art(url: track.cover, label: track.artist, size: 56, radius: 8),
            title: Text(track.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${track.artist} · ${track.station}, $_time'),
          ),
          const Divider(),
          ListTile(leading: const Icon(Icons.music_note), title: const Text('Ouvrir dans Spotify'), onTap: () => openLink(track.info.spotify)),
          ListTile(leading: const Icon(Icons.library_music), title: const Text('Ouvrir dans Apple Music'), onTap: () => openLink(track.info.appleMusic)),
          ListTile(
            leading: Icon(history.isFollowed(track.artist) ? Icons.notifications_off_outlined : Icons.notifications_outlined),
            title: Text(history.isFollowed(track.artist) ? 'Ne plus suivre ${track.artist}' : 'Suivre ${track.artist}'),
            onTap: () {
              history.toggleFollow(track.artist);
              Navigator.pop(context);
            },
          ),
          if (stations.list.any((s) => s.url == track.stationUrl))
            ListTile(
              leading: const Icon(Icons.radio),
              title: Text('Écouter ${track.station}'),
              onTap: () {
                player.playStation(stations.list.firstWhere((s) => s.url == track.stationUrl));
                Navigator.pop(context);
              },
            ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text('Copier'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: '« ${track.title} » de ${track.artist}, entendu sur ${track.station}'));
              Navigator.pop(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Retirer du journal'),
            onTap: () {
              history.remove(track.id);
              Navigator.pop(context);
            },
          ),
        ]),
      ),
    );
  }
}

class JournalPage extends StatefulWidget {
  const JournalPage({super.key});

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  String _query = '';

  static const _days = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
  static const _months = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];

  String _title(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (d == today) return 'Aujourd\'hui';
    if (d == today.subtract(const Duration(days: 1))) return 'Hier';
    final s = '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
    return s[0].toUpperCase() + s.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Journal'), actions: [
        PopupMenuButton<String>(
          onSelected: (_) async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Effacer tout le journal ?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Effacer')),
                ],
              ),
            );
            if (ok == true) history.clear();
          },
          itemBuilder: (_) => const [PopupMenuItem(value: 'clear', child: Text('Effacer le journal'))],
        ),
      ]),
      body: ListenableBuilder(
        listenable: history,
        builder: (context, _) {
          final days = history.days(_query);
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: SearchBar(hintText: 'Artiste, titre ou radio', leading: const Icon(Icons.search), onChanged: (v) => setState(() => _query = v)),
            ),
            Expanded(
              child: days.isEmpty
                  ? const EmptyState(icon: Icons.queue_music, title: 'Journal vide', text: 'Écoute une radio : ses morceaux s\'inscriront ici.')
                  : ListView(children: [
                      for (final (day, tracks) in days) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                          child: Text(_title(day), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                        ),
                        for (final t in tracks) HeardTile(track: t),
                      ],
                    ]),
            ),
          ]);
        },
      ),
    );
  }
}

class FollowedPage extends StatelessWidget {
  const FollowedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Artistes suivis')),
      body: ListenableBuilder(
        listenable: history,
        builder: (context, _) => ListView(children: [
          for (final a in history.followed)
            ListTile(
              leading: ArtistBubble(name: a, size: 44),
              title: Text(a),
              subtitle: Builder(builder: (_) {
                final n = history.heard.where((h) => normalize(h.artist).contains(normalize(a))).length;
                return Text(n == 0 ? 'Pas encore entendu' : '$n passage${n > 1 ? 's' : ''}');
              }),
              trailing: IconButton(tooltip: 'Ne plus suivre', icon: const Icon(Icons.notifications_off_outlined), onPressed: () => history.unfollow(a)),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
                'Player surveille tes radios favorites de Radio France toutes les 90 secondes, tant qu\'il est ouvert. Pour les autres radios, l\'artiste est repéré quand tu les écoutes.',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ]),
      ),
    );
  }
}

// MARK: Ton écoute

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  Period _period = Period.year;

  @override
  Widget build(BuildContext context) {
    final total = listening.total(_period);
    final days = listening.activeDays(_period);
    final buckets = listening.buckets(_period);
    final maxH = buckets.fold<double>(0.01, (a, b) => math.max(a, b.total));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Ton écoute')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(20), children: [
            SegmentedButton<Period>(
              segments: [for (final p in Period.values) ButtonSegment(value: p, label: Text(p.label))],
              selected: {_period},
              onSelectionChanged: (s) => setState(() => _period = s.first),
            ),
            const SizedBox(height: 24),
            Text(ListeningStats.hours(total), style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w900, height: 1)),
            Text('d\'écoute, sur $days jour${days > 1 ? 's' : ''}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: muted)),
            const SizedBox(height: 16),
            Row(children: [
              for (final k in MediaKind.values)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      CircleAvatar(radius: 5, backgroundColor: kindColor(k)),
                      const SizedBox(height: 6),
                      Text(ListeningStats.hours(listening.total(_period, k)), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      Text(kindLabel(k), style: TextStyle(fontSize: 12, color: muted)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 24),
            SizedBox(
              height: 180,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final b in buckets)
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: math.max(0.015, b.total / maxH),
                              child: ClipRRect(
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                                child: Column(children: [
                                  if (b.total == 0) Expanded(child: Container(color: Theme.of(context).colorScheme.outlineVariant)),
                                  for (final k in [MediaKind.episode, MediaKind.track, MediaKind.radio])
                                    if ((b.hours[k] ?? 0) > 0)
                                      Expanded(flex: math.max(1, (b.hours[k]! * 1000).round()), child: Container(color: kindColor(k))),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(b.label, style: TextStyle(fontSize: 10, color: muted), maxLines: 1, overflow: TextOverflow.clip),
                    ]),
                  ),
              ]),
            ),
            _ranks(context, 'Artistes', listening.topArtists(_period), round: true),
            _ranks(context, 'Albums', listening.top(MediaKind.track, _period)),
            _ranks(context, 'Radios', listening.top(MediaKind.radio, _period)),
            _ranks(context, 'Podcasts', listening.top(MediaKind.episode, _period)),
            const SizedBox(height: 20),
            Text('Ces chiffres restent sur ton appareil : Player ne les envoie nulle part.', textAlign: TextAlign.center, style: TextStyle(color: muted)),
          ]),
        ),
      ),
    );
  }

  Widget _ranks(BuildContext context, String title, List<Rank> ranks, {bool round = false}) {
    if (ranks.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 6),
        child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
      ),
      for (var i = 0; i < ranks.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            SizedBox(
              width: 34,
              child: Text('${i + 1}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: i == 0 ? scheme.primary : scheme.outline)),
            ),
            round ? ArtistBubble(name: ranks[i].name, size: 48) : Art(url: ranks[i].artwork, label: ranks[i].name, size: 48, radius: 8),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ranks[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (ranks[i].detail.isNotEmpty) Text(ranks[i].detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant)),
              ]),
            ),
            Text(ListeningStats.hours(ranks[i].seconds), style: TextStyle(color: scheme.onSurfaceVariant)),
          ]),
        ),
    ]);
  }
}

// MARK: Album du matin

class MorningSource {
  MorningSource(this.artist, {this.album, this.song, this.artwork});
  final String artist;
  final String? album, song, artwork;

  static MorningSource? current() {
    final c = player.current;
    if (c == null) return null;
    if (c.kind == MediaKind.track) {
      final parts = c.subtitle.split(' · ');
      if (parts.length < 2) return null;
      return MorningSource(parts.first, album: parts.sublist(1).join(' · '), artwork: c.artwork);
    }
    final t = player.track;
    if (c.kind == MediaKind.radio && t != null) return MorningSource(t.artist, song: t.title, artwork: player.coverUrl);
    return null;
  }
}

class MorningCard extends StatelessWidget {
  const MorningCard({super.key, required this.source});
  final MorningSource source;

  @override
  Widget build(BuildContext context) => ForYouPage._card(
        context,
        leading: Art(url: source.artwork, label: source.artist, size: 64, radius: 10),
        title: source.album ?? source.song ?? '',
        subtitle: '☀️ Album du matin · prépare ton post Threads',
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MorningAlbumPage(source: source))),
      );
}

class AlbumCard {
  AlbumCard(this.title, this.artist, this.year, this.artwork, this.appleMusic);
  final String title, artist, year;
  final String? artwork;
  final Uri? appleMusic;
  Uri get spotify => Uri.parse('https://open.spotify.com/search/${Uri.encodeComponent('$artist $title')}');

  static Future<AlbumCard?> lookup(MorningSource s) async {
    final byAlbum = s.album != null && s.album!.isNotEmpty;
    final uri = Uri.https('itunes.apple.com', '/search',
        {'term': '${s.artist} ${byAlbum ? s.album : s.song ?? ''}', 'entity': byAlbum ? 'album' : 'song', 'country': 'fr', 'limit': '5'});
    final json = await Net.getJson(uri.toString());
    final results = json is Map ? json['results'] : null;
    if (results is! List || results.isEmpty) return null;
    final wanted = normalize(s.artist);
    final r = (results.cast<Map>().where((x) => normalize(x['artistName'] as String? ?? '').contains(wanted)).firstOrNull ?? results.first) as Map;
    final title = (r['collectionName'] as String? ?? s.album ?? '')
        .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*(Remaster|Deluxe|Edition|Version|Expanded)[^\)\]]*[\)\]]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+-\s+(EP|Single)$'), '');
    return AlbumCard(title, r['artistName'] as String? ?? s.artist, (r['releaseDate'] as String? ?? '').padRight(4).substring(0, 4).trim(),
        (r['artworkUrl100'] as String?)?.replaceAll('100x100', '1000x1000'), Uri.tryParse(r['collectionViewUrl'] as String? ?? ''));
  }
}

class MorningAlbumPage extends StatefulWidget {
  const MorningAlbumPage({super.key, required this.source});
  final MorningSource source;

  @override
  State<MorningAlbumPage> createState() => _MorningAlbumPageState();
}

class _MorningAlbumPageState extends State<MorningAlbumPage> {
  AlbumCard? _card;
  bool _loading = true;
  final _text = TextEditingController();

  String get _intro => prefs.getString('morning-intro') ?? 'Bonjour, bonjour les amis Threads ☀️';

  @override
  void initState() {
    super.initState();
    AlbumCard.lookup(widget.source).then((c) {
      if (!mounted) return;
      setState(() {
        _card = c;
        _loading = false;
      });
      _compose();
    });
  }

  void _compose() {
    final s = widget.source;
    final title = _card?.title ?? s.album ?? s.song ?? '';
    final who = _card?.artist ?? s.artist;
    final year = _card?.year ?? '';
    final lines = [
      _intro,
      '',
      'L\'album de ce matin : « $title » de $who${year.isEmpty ? '' : ' ($year)'}.',
      '',
      '🎧 Spotify : ${(_card?.spotify ?? Uri.parse('https://open.spotify.com/search/${Uri.encodeComponent('$who $title')}'))}',
      if (_card?.appleMusic != null) '🍎 Apple Music : ${_card!.appleMusic}',
    ];
    _text.text = lines.join('\n');
    setState(() {});
  }

  Future<void> _editIntro() async {
    final c = TextEditingController(text: _intro);
    final v = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ta formule du matin'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (v != null && v.trim().isNotEmpty) {
      await prefs.setString('morning-intro', v.trim());
      _compose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.source;
    final cover = _card?.artwork ?? s.artwork;
    final count = _text.text.characters.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Album du matin'), actions: [
        IconButton(tooltip: 'Modifier la formule d\'accueil', icon: const Icon(Icons.format_quote), onPressed: _editIntro),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(20), children: [
            // L'affiche : pochette, mention « Album du matin », titre, artiste.
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                color: const Color(0xFF141414),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: imageFor(cover) != null
                        ? Image(image: imageFor(cover)!, fit: BoxFit.cover)
                        : Container(
                            decoration: const BoxDecoration(gradient: LinearGradient(colors: [_violet, _orange])),
                            child: const Icon(Icons.wb_sunny, color: Colors.white, size: 80)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('☀️  ALBUM DU MATIN',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                      const SizedBox(height: 6),
                      Text(_card?.title ?? s.album ?? s.song ?? '',
                          style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, fontFamily: 'serif'), maxLines: 2),
                      Text([_card?.artist ?? s.artist, _card?.year ?? ''].where((x) => x.isNotEmpty).join(' · '),
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 17)),
                    ]),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 22),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            else ...[
              const Text('Ton post', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 8),
              TextField(
                controller: _text,
                maxLines: 9,
                minLines: 6,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Text('$count / 500 caractères', style: TextStyle(fontSize: 12, color: count > 500 ? Colors.red : Theme.of(context).colorScheme.outline)),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: count == 0 || count > 500
                      ? null
                      : () => openLink(Uri.https('www.threads.net', '/intent/post', {'text': _text.text})),
                  icon: const Icon(Icons.alternate_email),
                  label: const Text('Publier sur Threads'),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _text.text));
                  snack(context, 'Texte copié.');
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copier le texte'),
              ),
              const SizedBox(height: 10),
              Text('« Publier » ouvre Threads avec le texte prêt.', textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
            ],
          ]),
        ),
      ),
    );
  }
}
