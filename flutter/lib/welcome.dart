// Welcome screens, as on Mac: what Player does, what it asks for and why, where to start.
// Shown once at first launch (and once after updating to 1.7.0), again from Settings > "See the welcome again".

import 'dart:io';

import 'package:flutter/material.dart';

import 'albums_page.dart';
import 'design.dart';
import 'folders.dart';
import 'l10n/l10n.dart';
import 'music_sources.dart';
import 'nextcloud.dart';
import 'podcasts_page.dart' show PodcastSearchPage;
import 'radios_page.dart' show SearchPage;
import 'stores.dart';
import 'ui.dart';

const _seenKey = 'welcome-seen';

/// Opens the welcome screens if they have never been shown. Returns true if they open.
bool showWelcomeIfNeeded(BuildContext context) {
  if (prefs.getBool(_seenKey) ?? false) return false;
  showWelcome(context);
  return true;
}

Future<void> showWelcome(BuildContext context) {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => wide
        ? Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680, maxHeight: 660), child: const WelcomeView()),
          )
        : const Dialog.fullscreen(child: SafeArea(child: WelcomeView())),
  );
}

class WelcomeView extends StatefulWidget {
  const WelcomeView({super.key});

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView> {
  int _page = 0;

  void _finish() {
    prefs.setBool(_seenKey, true);
    Navigator.of(context).pop();
  }

  /// Closes the welcome screens, then runs the chosen first step.
  void _then(Future<void> Function(NavigatorState nav) action) {
    final nav = Navigator.of(context);
    _finish();
    action(nav);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pages = [_intro, _privacy, _start];
    // Same look as the app: neutral surface, hairline separators, accent only on what is active.
    return Material(
      color: Colors.transparent,
      child: Column(children: [
      Expanded(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: SingleChildScrollView(
            key: ValueKey(_page),
            padding: const EdgeInsets.fromLTRB(32, 28, 32, 16),
            child: pages[_page](context),
          ),
        ),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(children: [
          Semantics(
            label: tr.welcomeStep(_page + 1, pages.length),
            child: Row(children: [
              for (var i = 0; i < pages.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: i == _page ? scheme.primary : scheme.outline.withValues(alpha: 0.5)),
                ),
            ]),
          ),
          const Spacer(),
          if (_page > 0) TextButton(onPressed: () => setState(() => _page--), child: Text(tr.back)),
          if (_page == 0) TextButton(onPressed: _finish, child: Text(tr.skip)),
          const SizedBox(width: 8),
          FilledButton(
            autofocus: true,
            onPressed: _page < pages.length - 1 ? () => setState(() => _page++) : _finish,
            child: Text(_page < pages.length - 1 ? tr.continueButton : tr.getStarted),
          ),
        ]),
      ),
    ]),
    );
  }

  Widget _intro(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        // The icon with a soft halo of the accent.
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.35), blurRadius: 32, spreadRadius: -4, offset: const Offset(0, 8))],
          ),
          child: Image.asset('assets/icon-rounded.png', width: 76, height: 76, errorBuilder: (_, __, ___) => const SizedBox(width: 76, height: 76)),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.welcomeTitle, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4)),
            const SizedBox(height: 4),
            Text(tr.welcomeSubtitle, style: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant)),
          ]),
        ),
      ]),
      const SizedBox(height: 24),
      _Feature(icon: Icons.radio, title: tr.welcomeRadiosTitle, text: tr.welcomeRadiosText),
      _Feature(icon: Icons.album, title: tr.welcomeAlbumsTitle, text: tr.welcomeAlbumsText),
      _Feature(icon: Icons.favorite_border, title: tr.welcomeArtistsTitle, text: tr.welcomeArtistsText),
      _Feature(icon: Icons.mic, title: tr.welcomePodcastsTitle, text: tr.welcomePodcastsText),
      _Feature(
          icon: Icons.tune,
          title: tr.welcomeMoreTitle,
          text: Platform.isAndroid ? tr.welcomeMoreTextAndroid : tr.welcomeMoreTextDesktop),
      const SizedBox(height: 4),
      Text(tr.welcomeSelection, style: TextStyle(color: scheme.onSurfaceVariant)),
    ]);
  }

  Widget _privacy(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.welcomeAsksTitle, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
      const SizedBox(height: 8),
      Text(tr.welcomeAsksText, style: TextStyle(color: scheme.onSurfaceVariant)),
      const SizedBox(height: 18),
      _Permission(icon: Icons.folder_outlined, title: tr.welcomeFoldersTitle, text: tr.welcomeFoldersText),
      if (Platform.isAndroid) _Permission(icon: Icons.notifications_outlined, title: tr.welcomeNotificationsTitle, text: tr.welcomeNotificationsText),
      _Permission(icon: Icons.key_outlined, title: tr.welcomePasswordsTitle, text: tr.welcomePasswordsText),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.green.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(PlayerDesign.radius),
          border: Border.all(color: Colors.green.withValues(alpha: 0.28)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.back_hand, color: Colors.green.shade600, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(tr.welcomeNoTracking)),
        ]),
      ),
    ]);
  }

  Widget _start(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cards = [
      _StartCard(
          icon: Icons.travel_explore,
          title: tr.welcomeSearchRadio,
          text: tr.welcomeSearchRadioText,
          onTap: () => _then((nav) async => nav.push(MaterialPageRoute(builder: (_) => const SearchPage(standalone: true))))),
      _StartCard(
          icon: Icons.file_download_outlined,
          title: tr.importRadioPlaylist,
          text: tr.playlistFormats,
          onTap: () => _then((nav) async {
                final paths = await pickFiles();
                if (paths.isNotEmpty) await stations.importFiles(paths);
              })),
      _StartCard(
          icon: Icons.create_new_folder_outlined,
          title: tr.welcomeAddMusic,
          text: Platform.isAndroid ? tr.welcomeAddMusicTextAndroid : tr.welcomeAddMusicTextDesktop,
          onTap: () => _then((nav) async => folders.pick())),
      _StartCard(
          icon: Icons.cloud_outlined,
          title: tr.connectNextcloud,
          text: tr.welcomeNextcloudText,
          onTap: () => _then((nav) async => nav.push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage())))),
      _StartCard(
          icon: Icons.cloud_sync_outlined,
          title: tr.welcomeOtherClouds,
          text: tr.welcomeOtherCloudsText,
          onTap: () => _then((nav) async => openMusicSources(nav.context))),
      _StartCard(
          icon: Icons.library_music_outlined,
          title: tr.bandcampOrSubsonic,
          text: tr.welcomeSubsonicText,
          onTap: () => _then((nav) async => AlbumsPage.openSubsonic(nav.context))),
      _StartCard(
          icon: Icons.podcasts,
          title: tr.searchPodcast,
          text: tr.welcomePodcastText,
          onTap: () => _then((nav) async => nav.push(MaterialPageRoute(builder: (_) => const PodcastSearchPage())))),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.welcomeStartTitle, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
      const SizedBox(height: 8),
      Text(tr.welcomeStartText, style: TextStyle(color: scheme.onSurfaceVariant)),
      const SizedBox(height: 18),
      LayoutBuilder(builder: (context, box) {
        final two = box.maxWidth >= 480;
        final w = two ? (box.maxWidth - 12) / 2 : box.maxWidth;
        return Wrap(spacing: 12, runSpacing: 12, children: [for (final c in cards) SizedBox(width: w, child: c)]);
      }),
    ]);
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _IconTile(icon),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 2),
            Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}

class _Permission extends StatelessWidget {
  const _Permission({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _IconTile(icon),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({required this.icon, required this.title, required this.text, required this.onTap});
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = BorderRadius.circular(PlayerDesign.radius);
    // Card with a hairline edge, as in the rest of the app.
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: scheme.outlineVariant)),
      child: InkWell(
        borderRadius: r,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            _IconTile(icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Icon on a tinted square of the accent: the same mark on all the welcome screens.
class _IconTile extends StatelessWidget {
  const _IconTile(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(PlayerDesign.smallRadius + 2),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.25)),
      ),
      child: Icon(icon, size: 19, color: scheme.primary),
    );
  }
}
