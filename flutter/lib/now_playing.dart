// Full player, in the spirit of Music: background in the artwork's colors, thin bar with elapsed
// and remaining time, LIVE for radio stations, speed, timer, alarm, queue.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'alarm.dart';
import 'audio_quality.dart';
import 'chapters.dart';
import 'desktop_window.dart';
import 'equalizer.dart';
import 'for_you.dart';
import 'history.dart';
import 'design.dart';
import 'l10n/l10n.dart';
import 'lyrics.dart';
import 'models.dart';
import 'play_store.dart';
import 'player.dart';
import 'pocket_player.dart';
import 'radios_page.dart' show StationTile;
import 'recorder.dart';
import 'skin_decks.dart';
import 'stores.dart';
import 'themes.dart';
import 'ui.dart';

const _openKey = 'now-playing-open';

/// Whether the full player was open when Player was closed.
bool get wasNowPlayingOpen => prefs.getBool(_openKey) ?? false;

/// Opens the full player. Remembered while it is open, so that Player reopens on it.
Future<void> openNowPlaying(BuildContext context) async {
  prefs.setBool(_openKey, true);
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NowPlayingPage(), fullscreenDialog: true));
  prefs.setBool(_openKey, false);
}

class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Escape closes the full player (the other shortcuts are shared by the whole app).
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context)},
      child: Focus(autofocus: true, child: _page()),
    );
  }

  Widget _page() {
    return ListenableBuilder(
      listenable: Listenable.merge([player, stations, recorder, history, lyricsModel.visible, themeSettings, equalizer]),
      builder: (context, _) {
        final c = player.current;
        final skin = themeSettings.skin;
        final palette = skin.palette;
        // Player theme: background in the artwork's colors. The other themes have their own colors.
        final tint = skin == PlayerSkin.standard ? player.tint : null;
        final top = tint?.$1 ?? palette.background.first;
        final bottom = tint?.$2 ?? palette.background.last;
        return Theme(
          data: ThemeData(colorScheme: PlayerDesign.scheme(Brightness.dark, skin == PlayerSkin.standard ? themeSettings.accentFor(Brightness.dark) : palette.accent), useMaterial3: true, fontFamily: palette.font),
          child: Scaffold(
            backgroundColor: bottom,
            body: AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom])),
              child: Stack(children: [
                // Artwork halo, very blurred, behind the whole player (Player theme).
                if (c != null && skin == PlayerSkin.standard)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.35,
                        child: ImageFiltered(
                          imageFilter: ui.ImageFilter.blur(sigmaX: 90, sigmaY: 90, tileMode: TileMode.decal),
                          child: FittedBox(
                            fit: BoxFit.cover,
                            clipBehavior: Clip.hardEdge,
                            child: Art(url: player.coverUrl, label: c.title, size: 300, radius: 0),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (c != null && skin == PlayerSkin.standard)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black.withValues(alpha: 0.15), Colors.black.withValues(alpha: 0.55)],
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  child: c == null
                      ? Center(child: Text(tr.chooseSomething))
                      : LayoutBuilder(builder: (context, box) {
                          // Large screen (desktop): artwork on the left, controls on the right.
                          final wide = box.maxWidth >= 680 && box.maxWidth > box.maxHeight * 1.1;
                          if (skin.hasDeck) return _deckLayout(context, box, c, skin, wide: wide);
                          return wide ? _wideLayout(context, box, c) : _narrowLayout(context, box, c);
                        }),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: SafeArea(
                    child: IconButton(
                      tooltip: tr.minimizeEsc,
                      color: Colors.white,
                      icon: const Icon(Icons.keyboard_arrow_down, size: 30),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ),
                // Windows and Linux: switch to the small window that stays above the others.
                if (desktopWindow.available)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: SafeArea(
                      child: IconButton(
                        tooltip: tr.miniPlayerShortcut,
                        color: Colors.white,
                        icon: const Icon(Icons.picture_in_picture_alt_rounded, size: 24),
                        onPressed: desktopWindow.enterMini,
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }

  /// Retro 2000 and Hi-fi 80: the front panel holds everything, except the volume and the bottom bar.
  Widget _deckLayout(BuildContext context, BoxConstraints box, Media c, PlayerSkin skin, {required bool wide}) {
    final style = DeckStyle.of(skin);
    return Center(
      child: SizedBox(
        width: (box.maxWidth - 32).clamp(200.0, wide ? 980.0 : 560.0),
        child: Column(children: [
          const SizedBox(height: 56),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: wide ? 500 : 900),
                child: SkinDeck(
                  skin: skin,
                  media: c,
                  wide: wide,
                  showLyrics: _showLyrics(c),
                  seek: _ScrubBar(fill: skin.palette.lcd, track: skin.palette.display, ink: style.ink),
                  accessories: _accessories(context, c, style.ink),
                ),
              ),
            ),
          ),
          if (player.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(player.error!, style: const TextStyle(color: Colors.white70, fontSize: 13)),
            ),
          if (c.kind == MediaKind.radio && recorder.isRecording) const Padding(padding: EdgeInsets.only(top: 8), child: _RecordingBadge()),
          if (c.kind == MediaKind.episode && player.chapters.isNotEmpty) ...[
            const SizedBox(height: 12),
            const _ChapterLine(),
          ],
          SizedBox(
            width: 460,
            child: Column(children: [
              if (Platform.isWindows || Platform.isLinux) ...[const SizedBox(height: 10), _volume()],
              const SizedBox(height: 12),
              _bottomBar(context, c),
            ]),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  /// Phone or narrow window: one column, the artwork takes the remaining space.
  Widget _narrowLayout(BuildContext context, BoxConstraints box, Media c) {
    final width = (box.maxWidth - 48).clamp(200.0, 460.0);
    return Center(
      child: SizedBox(
        width: width,
        child: Column(children: [
          const SizedBox(height: 56),
          Expanded(
            child: LayoutBuilder(
              builder: (context, b) => _showLyrics(c)
                  ? const LyricsView(fontSize: 22)
                  : Center(child: _artwork((b.maxWidth < b.maxHeight ? b.maxWidth : b.maxHeight) - 8, c)),
            ),
          ),
          const SizedBox(height: 20),
          ..._panel(context, c),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  /// Desktop: artwork on the left, titles and controls on the right, everything fits in the window.
  Widget _wideLayout(BuildContext context, BoxConstraints box, Media c) {
    final panel = (box.maxWidth * 0.36).clamp(340.0, 460.0);
    var art = box.maxHeight - 120;
    final room = box.maxWidth - panel - 64 - 56;
    if (art > room) art = room;
    if (art > 600) art = 600;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          // The lyrics take the place of the artwork.
          _showLyrics(c) ? SizedBox(width: art, height: art, child: const LyricsView(fontSize: 26)) : _artwork(art, c),
          const SizedBox(width: 56),
          SizedBox(
            width: panel,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: _panel(context, c)),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _panel(BuildContext context, Media c) => [
        _titles(context, c),
        if (player.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(player.error!, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ),
        if (c.kind == MediaKind.episode && player.chapters.isNotEmpty) ...[
          const SizedBox(height: 12),
          const _ChapterLine(),
        ],
        const SizedBox(height: 18),
        c.kind == MediaKind.radio ? _LiveBar(program: player.program) : const _ScrubBar(),
        const SizedBox(height: 14),
        // Pocket theme: the wheel already has these buttons (unless the lyrics hide it).
        if (themeSettings.skin != PlayerSkin.pocket || _showLyrics(c)) _controls(c),
        if (Platform.isWindows || Platform.isLinux) ...[const SizedBox(height: 14), _volume()],
        const SizedBox(height: 26),
        _bottomBar(context, c),
      ];

  /// Lyrics shown in place of the artwork (album tracks only).
  bool _showLyrics(Media c) => c.kind == MediaKind.track && lyricsModel.visible.value;

  /// Large when playing, smaller when paused, as in Music.
  Widget _artwork(double width, Media c) {
    if (width < 80) width = 80;
    final skin = themeSettings.skin;
    if (skin == PlayerSkin.pocket) {
      // The pocket player stands upright in the artwork's place; its wheel holds the controls.
      return SizedBox(
        width: width,
        height: width,
        child: Center(child: Builder(builder: (context) => PocketPlayer(height: width, media: c, onMenu: () => Navigator.maybePop(context)))),
      );
    }
    if (skin != PlayerSkin.standard) {
      // Themes dress the artwork (record, cassette, front panel, neon); it keeps its size.
      return SizedBox(
        width: width,
        height: width,
        child: Center(
          child: SkinArtwork(
            skin: skin,
            size: width * 0.92,
            playing: player.isPlaying,
            label: player.track?.title ?? c.title,
            child: Art(url: player.coverUrl, label: c.title, size: width, radius: 0),
          ),
        ),
      );
    }
    final side = player.isPlaying ? width : width * 0.82;
    return SizedBox(
      width: width,
      height: width,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutBack,
          width: side,
          height: side,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: player.isPlaying ? 0.4 : 0.2), blurRadius: player.isPlaying ? 28 : 12, offset: const Offset(0, 12))],
          ),
          child: Art(url: player.coverUrl, label: c.title, size: side, radius: 12),
        ),
      ),
    );
  }

  Widget _titles(BuildContext context, Media c) {
    final t = player.track;
    final skin = themeSettings.skin;
    final p = skin.palette;
    final names = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(t?.title ?? c.title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: p.text)),
      Text(t?.artist ?? c.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 22, color: p.secondary)),
      // Sound quality, as on Mac: format, bitrate, sample rate.
      ListenableBuilder(
        listenable: audioQuality,
        builder: (context, _) {
          final q = audioQuality.current;
          if (q == null || q.isEmpty) return const SizedBox.shrink();
          final color = p.secondary;
          final badge = q.isHiRes ? tr.hiResBadge : (q.isLossless ? tr.losslessBadge : null);
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (badge != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(4)),
                  child: Text(badge, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(q.label,
                    semanticsLabel: tr.soundQuality(q.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
              ),
            ]),
          );
        },
      ),
    ]);
    return Row(children: [
      Expanded(child: names),
      ..._accessories(context, c, Colors.white),
    ]);
  }

  /// Favorite star and ••• menu.
  List<Widget> _accessories(BuildContext context, Media c, Color color) {
    final t = player.track;
    final s = c.station;
    return [
      if (s != null && stations.contains(s.url))
        IconButton(
          tooltip: stations.isFavorite(s) ? tr.removeFromFavorites : tr.addToFavorites,
          icon: Icon(stations.isFavorite(s) ? Icons.star_rounded : Icons.star_outline_rounded, size: 28, color: color),
          onPressed: () => stations.toggleFavorite(s),
        ),
      PopupMenuButton<String>(
        tooltip: tr.moreOptions,
        icon: Icon(Icons.more_horiz, color: color, size: 28),
        onSelected: (v) {
          switch (v) {
            case 'add':
              stations.add(s!);
            case 'spotify':
              openLink(t!.spotify);
            case 'apple':
              openLink(t!.appleMusic);
            case 'played':
              EpisodeProgress.markPlayed(c.id);
            case 'notes':
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => DraggableScrollableSheet(
                  expand: false,
                  builder: (_, controller) => ListView(controller: controller, padding: const EdgeInsets.all(20), children: [
                    Text(c.title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Text(c.notes ?? ''),
                  ]),
                ),
              );
            case 'alarm':
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AlarmPage()));
            case 'morning':
              final m = MorningSource.current();
              if (m != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => MorningAlbumPage(source: m)));
            case 'follow':
              history.toggleFollow(t!.artist);
            case 'record':
              recorder.start(s!);
            case 'record60':
              recorder.start(s!, minutes: 60);
            case 'stoprecord':
              recorder.stop();
            case 'chapters':
              showChapters(context);
            case 'logo':
              StationTile.changeLogo(context, s!);
          }
        },
        itemBuilder: (_) => [
          if (s != null && !stations.contains(s.url)) PopupMenuItem(value: 'add', child: Text(tr.addToMyRadios)),
          if (t != null) PopupMenuItem(value: 'spotify', child: Text(tr.openInSpotify)),
          if (t != null) PopupMenuItem(value: 'apple', child: Text(tr.openInAppleMusic)),
          if (c.kind == MediaKind.episode && (c.notes ?? '').isNotEmpty) PopupMenuItem(value: 'notes', child: Text(tr.episodeNotes)),
          if (c.kind == MediaKind.episode) PopupMenuItem(value: 'played', child: Text(tr.markAsPlayed)),
          if (MorningSource.current() != null) PopupMenuItem(value: 'morning', child: Text(tr.morningAlbumMenu)),
          if (t != null && c.kind == MediaKind.radio)
            PopupMenuItem(value: 'follow', child: Text(history.isFollowed(t.artist) ? tr.unfollowArtist(t.artist) : tr.followArtist(t.artist))),
          if (s != null && recorder.isRecordingStation(s)) PopupMenuItem(value: 'stoprecord', child: Text(tr.stopRecording)),
          if (hasRecording && s != null && !recorder.isRecording) PopupMenuItem(value: 'record', child: Text(tr.record)),
          if (hasRecording && s != null && !recorder.isRecording) PopupMenuItem(value: 'record60', child: Text(tr.recordOneHour)),
          if (player.chapters.isNotEmpty) PopupMenuItem(value: 'chapters', child: Text(tr.chapters)),
          if (s != null && stations.contains(s.url)) PopupMenuItem(value: 'logo', child: Text(tr.changeLogo)),
          PopupMenuItem(value: 'alarm', child: Text(tr.alarm)),
        ],
      ),
    ];
  }

  Widget _controls(Media c) {
    final episode = c.kind == MediaKind.episode;
    final playIcon = player.isPlaying ? (c.kind == MediaKind.radio ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded;
    return Row(children: [
      Expanded(
        child: IconButton(
          iconSize: 40,
          color: Colors.white,
          tooltip: episode ? tr.back15 : tr.previous,
          icon: Icon(episode ? Icons.replay : Icons.skip_previous_rounded),
          onPressed: () => episode ? player.skip(-15) : player.previous(),
        ),
      ),
      Expanded(
        child: player.isLoading
            ? const Center(child: SizedBox(width: 44, height: 44, child: CircularProgressIndicator(color: Colors.white)))
            : Center(
                child: IconButton.filled(
                  iconSize: 44,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    fixedSize: const Size(72, 72),
                    elevation: 6,
                    shadowColor: Colors.black54,
                  ),
                  tooltip: player.isPlaying ? tr.pause : tr.listen,
                  icon: Icon(playIcon),
                  onPressed: player.toggle,
                ),
              ),
      ),
      Expanded(
        child: IconButton(
          iconSize: 40,
          color: Colors.white,
          tooltip: episode ? tr.forward30 : tr.next,
          icon: Icon(episode ? Icons.forward_30 : Icons.skip_next_rounded),
          onPressed: () => episode ? player.skip(30) : player.next(),
        ),
      ),
    ]);
  }

  /// Player volume (Windows, Linux); on Android, it is the phone's buttons.
  Widget _volume() => Row(children: [
        const Icon(Icons.volume_mute, size: 18, color: Colors.white60),
        Expanded(
          child: SliderTheme(
            data: const SliderThemeData(
              trackHeight: 6,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 0),
              overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: Colors.white70,
              inactiveTrackColor: Colors.white24,
            ),
            child: Slider(value: player.volume, onChanged: player.setVolume),
          ),
        ),
        const Icon(Icons.volume_up, size: 18, color: Colors.white60),
      ]);

  Widget _bottomBar(BuildContext context, Media c) {
    // Each option has its name below the icon: nothing to guess.
    Widget slot(Widget w, [String? label]) => Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            w,
            if (label != null) Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          ]),
        );
    return IconTheme(
      data: const IconThemeData(color: Colors.white70, size: 24),
      child: Row(children: [
        if (c.kind == MediaKind.episode) slot(_speedMenu(), tr.speed),
        slot(_sleepMenu(context, c), tr.sleepTimer),
        if (Equalizer.supported)
          slot(IconButton(
            tooltip: tr.equalizer,
            isSelected: equalizer.active,
            icon: const Icon(Icons.equalizer),
            selectedIcon: const Icon(Icons.equalizer, color: Colors.white),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EqualizerPage())),
          ), tr.equalizer),
        if (c.kind == MediaKind.radio)
          slot(IconButton(
            tooltip: tr.alarm,
            icon: const Icon(Icons.alarm),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AlarmPage())),
          ), tr.alarm),
        if (c.kind == MediaKind.track)
          slot(IconButton(
            tooltip: lyricsModel.visible.value ? tr.showCover : tr.showLyrics,
            isSelected: lyricsModel.visible.value,
            icon: const Icon(Icons.lyrics_outlined),
            selectedIcon: const Icon(Icons.lyrics, color: Colors.white),
            onPressed: () => lyricsModel.visible.value = !lyricsModel.visible.value,
          ), tr.lyrics),
        if (c.kind == MediaKind.episode && player.chapters.isNotEmpty)
          slot(IconButton(tooltip: tr.chapters, icon: const Icon(Icons.toc), onPressed: () => showChapters(context)), tr.chapters),
        if (c.kind != MediaKind.radio)
          slot(IconButton(
            tooltip: tr.upNext,
            icon: const Icon(Icons.queue_music),
            onPressed: player.queue.length < 2 ? null : () => _showQueue(context),
          ), tr.upNext),
      ]),
    );
  }

  Widget _speedMenu() => PopupMenuButton<double>(
        tooltip: tr.speedAndEffects,
        onSelected: (v) {
          if (v == -1) {
            player.setSkipSilence(!player.skipSilence);
          } else if (v == -2) {
            player.setVoiceBoost(!player.voiceBoost);
          } else {
            player.setRate(v);
          }
        },
        itemBuilder: (_) => [
          for (final r in const [0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
            CheckedPopupMenuItem(value: r, checked: r == player.rate, child: Text(speedLabel(r))),
          if (player.hasEffects) ...[
            const PopupMenuDivider(),
            CheckedPopupMenuItem(value: -1.0, checked: player.skipSilence, child: Text(tr.skipSilence)),
            CheckedPopupMenuItem(value: -2.0, checked: player.voiceBoost, child: Text(tr.voiceBoost)),
          ],
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(border: Border.all(color: Colors.white54), borderRadius: BorderRadius.circular(20)),
          child: Text(speedLabel(player.rate), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
        ),
      );

  static String speedLabel(double r) {
    final s = r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toString().replaceAll('.', ',');
    return '$s×';
  }

  Widget _sleepMenu(BuildContext context, Media c) => PopupMenuButton<int>(
        tooltip: tr.sleepTimer,
        onSelected: (m) {
          if (m == 0) {
            player.sleepAfter(null);
          } else if (m == -1) {
            player.sleepAtEndOfItem();
          } else {
            player.sleepAfter(m);
          }
        },
        itemBuilder: (_) => [
          if (player.sleepAt != null || player.sleepAtEnd) PopupMenuItem(value: 0, child: Text(tr.turnOffTimer)),
          if (c.kind != MediaKind.radio)
            PopupMenuItem(value: -1, child: Text(c.kind == MediaKind.episode ? tr.endOfEpisode : tr.endOfTrack)),
          for (final m in const [5, 15, 30, 45, 60, 90]) PopupMenuItem(value: m, child: Text(tr.inMinutes(m))),
        ],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(player.sleepAt == null && !player.sleepAtEnd ? Icons.bedtime_outlined : Icons.bedtime, color: Colors.white70),
            if (player.sleepAt != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(TimeOfDay.fromDateTime(player.sleepAt!).format(context), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ),
            if (player.sleepAtEnd) Padding(padding: EdgeInsets.only(left: 6), child: Text(tr.timerEnd, style: TextStyle(color: Colors.white70, fontSize: 12))),
          ]),
        ),
      );

  void _showQueue(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: player,
        builder: (context, _) => ListView(children: [
          Padding(padding: EdgeInsets.all(16), child: Text(tr.upNext, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          for (var i = 0; i < player.queue.length; i++)
            ListTile(
              leading: Art(url: player.queue[i].artwork, label: player.queue[i].title, size: 40, radius: 6),
              title: Text(player.queue[i].title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: i == player.queueIndex ? FontWeight.bold : null)),
              subtitle: Text(player.queue[i].subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: i == player.queueIndex ? const Icon(Icons.graphic_eq) : null,
              enabled: i >= player.queueIndex,
              onTap: () => player.jump(i),
            ),
        ]),
      ),
    );
  }
}

/// Thin progress bar, elapsed time on the left and remaining on the right.
class _ScrubBar extends StatefulWidget {
  const _ScrubBar({this.fill, this.track, this.ink});

  /// Colors of the front panel the bar is on (null: white, over the artwork's colors).
  final Color? fill, track, ink;

  @override
  State<_ScrubBar> createState() => _ScrubBarState();
}

class _ScrubBarState extends State<_ScrubBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player.position, player.duration]),
      builder: (context, _) {
        final total = player.duration.value ?? Duration.zero;
        final max = total.inMilliseconds > 0 ? total.inMilliseconds.toDouble() : 1.0;
        final pos = (_drag ?? player.position.value.inMilliseconds.toDouble()).clamp(0.0, max);
        final active = _drag != null;
        return Column(children: [
          SliderTheme(
            data: SliderThemeData(
              trackHeight: active ? 12 : 7,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 0),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: widget.fill ?? (active ? Colors.white : Colors.white70),
              inactiveTrackColor: widget.track ?? Colors.white24,
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Slider(
              value: pos,
              max: max,
              onChanged: (v) => setState(() => _drag = v),
              onChangeEnd: (v) {
                player.seek(Duration(milliseconds: v.round()));
                setState(() => _drag = null);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Row(children: [
              Text(formatDuration(Duration(milliseconds: pos.round())), style: TextStyle(color: widget.ink ?? Colors.white60, fontSize: 12)),
              const Spacer(),
              if (player.current?.kind == MediaKind.episode && player.rate != 1)
                Text(NowPlayingPage.speedLabel(player.rate), style: TextStyle(color: widget.ink ?? Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
              const Spacer(),
              Text(total.inMilliseconds > 0 ? '-${formatDuration(total - Duration(milliseconds: pos.round()))}' : '--:--',
                  style: TextStyle(color: widget.ink ?? Colors.white60, fontSize: 12)),
            ]),
          ),
        ]);
      },
    );
  }
}

class _RecordingBadge extends StatelessWidget {
  const _RecordingBadge();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.fiber_manual_record, size: 10, color: Colors.red),
          const SizedBox(width: 4),
          Text(tr.recBadge, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
        ]),
      );
}

/// For a radio station: a full bar and the LIVE label.
class _LiveBar extends StatelessWidget {
  const _LiveBar({this.program});
  final String? program;

  @override
  Widget build(BuildContext context) => Column(children: [
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (recorder.isRecording)
            const Padding(padding: EdgeInsets.only(right: 8), child: _RecordingBadge()),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(4)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.circle, size: 8, color: playerRedDark),
              SizedBox(width: 5),
              Text(tr.liveBadge, style: TextStyle(color: Colors.black, fontSize: 11, fontWeight: FontWeight.w900)),
            ]),
          ),
          if (program != null)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(program!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ),
            ),
        ]),
      ]);
}


/// Title of the current chapter, above the progress bar.
class _ChapterLine extends StatelessWidget {
  const _ChapterLine();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Duration>(
        valueListenable: player.position,
        builder: (context, pos, _) {
          final c = Chapters.current(player.chapters, pos);
          if (c == null) return const SizedBox.shrink();
          return Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: Colors.white.withValues(alpha: 0.14),
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => showChapters(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.toc, size: 16, color: Colors.white70),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 300),
                      child: Text(c.title.isEmpty ? tr.chapter : c.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 13)),
                    ),
                    const Icon(Icons.chevron_right, size: 16, color: Colors.white70),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
