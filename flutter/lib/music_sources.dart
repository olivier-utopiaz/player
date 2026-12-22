// "Music sources": everything the Albums tab reads, in one place.
// Folders on this device (including folders synced by a cloud app), Nextcloud (read directly),
// Bandcamp or Subsonic, and how to reach the other clouds on this system.

import 'dart:io';

import 'package:flutter/material.dart';

import 'albums_page.dart';
import 'folders.dart';
import 'l10n/l10n.dart';
import 'nextcloud.dart';
import 'subsonic.dart';
import 'ui.dart';

/// Empty Albums tab text, adapted to the system.
String addMusicFolderHelp() => Platform.isAndroid
    ? tr.addMusicFolderHelpAndroid
    : Platform.isWindows
        ? tr.addMusicFolderHelpWindows
        : tr.addMusicFolderHelpLinux;

/// How to use OneDrive, Google Drive and other clouds on this system.
String cloudHelp() => Platform.isAndroid
    ? tr.cloudHelpAndroid
    : Platform.isWindows
        ? tr.cloudHelpWindows
        : tr.cloudHelpLinux;

void openMusicSources(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MusicSourcesPage()));

/// Asks for confirmation, then takes a music folder out of Player. The files stay where they are.
Future<void> confirmRemoveFolder(BuildContext context, String root) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr.removeFolderQuestion(FolderLibrary.nameOf(root))),
      content: Text(tr.removeFolderHelp),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr.cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr.remove)),
      ],
    ),
  );
  if (ok == true) folders.remove(root);
}

class MusicSourcesPage extends StatelessWidget {
  const MusicSourcesPage({super.key});

  Future<void> _pick(BuildContext context) async {
    final error = await folders.pick();
    if (error != null && context.mounted) snack(context, error);
  }

  Widget _root(BuildContext context, String r) => ListTile(
        leading: Icon(FolderLibrary.isRemote(r) ? Icons.cloud_outlined : Icons.folder),
        title: Text(FolderLibrary.nameOf(r)),
        subtitle: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: IconButton(tooltip: tr.remove, icon: const Icon(Icons.delete_outline), onPressed: () => confirmRemoveFolder(context, r)),
      );

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(tr.musicSources)),
      body: ListenableBuilder(
        listenable: Listenable.merge([folders, subsonic]),
        builder: (context, _) {
          final local = folders.roots.where((r) => !FolderLibrary.isRemote(r)).toList();
          final remote = folders.roots.where(FolderLibrary.isRemote).toList();
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(tr.musicSourcesHelp, style: muted)),
            SectionHeader(Platform.isAndroid ? tr.sourcesPhoneFolders : tr.sourcesComputerFolders),
            for (final r in local) _root(context, r),
            if (local.isEmpty) ListTile(title: Text(tr.sourcesNoFolder, style: muted)),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: Text(tr.addFolder),
              onTap: () => _pick(context),
            ),
            SectionHeader(tr.sourcesNextcloud),
            for (final r in remote) _root(context, r),
            if (remote.isEmpty) ListTile(title: Text(tr.sourcesNoNextcloud, style: muted)),
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: Text(remote.isEmpty ? tr.connectNextcloud : tr.addNextcloud),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage())),
            ),
            SectionHeader(tr.bandcampAndSubsonic),
            ListTile(
              leading: const Icon(Icons.library_music_outlined),
              title: Text(subsonic.isConfigured ? subsonic.displayName : tr.bandcampOrSubsonic),
              subtitle: Text(subsonic.isConfigured ? subsonic.username : tr.notConnected),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => AlbumsPage.openSubsonic(context),
            ),
            SectionHeader(tr.sourcesOtherClouds),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(cloudHelp())),
            const SizedBox(height: 16),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(tr.removeFolderHelp, style: muted)),
          ]);
        },
      ),
    );
  }
}
