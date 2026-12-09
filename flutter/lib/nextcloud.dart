// Live Nextcloud (WebDAV): your albums played without downloading them first.
// Sign-in in the browser (Login Flow v2): Player never sees your password.
// Nextcloud creates a revocable app password, stored in the device's vault.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'folders.dart';
import 'l10n/l10n.dart';
import 'stores.dart';
import 'ui.dart';
import 'vault.dart';

class NextcloudAccount {
  NextcloudAccount(this.server, this.login, this.userId);
  NextcloudAccount.fromJson(Map<String, dynamic> j)
      : server = j['server'] as String,
        login = j['login'] as String,
        userId = j['userId'] as String;

  final String server, login, userId;
  String get id => '$login@$server';
  String get davRoot => '$server/remote.php/dav/files/${Uri.encodeComponent(userId)}';
  Map<String, dynamic> toJson() => {'server': server, 'login': login, 'userId': userId};

  /// Is the URL on this server? (not just "starts with": https://cloud.exemple.fr
  /// must not cover https://cloud.exemple.fr.autre-site.net, otherwise the password would be sent there)
  bool covers(String url) => url == server || url.startsWith('$server/') || url.startsWith('$server?');
}

final nextcloud = Nextcloud();

class Nextcloud {
  List<NextcloudAccount> accounts = [];
  final Map<String, String> _passwords = {};

  Future<void> load() async {
    try {
      accounts = (jsonDecode(prefs.getString('nextcloud-accounts') ?? '[]') as List)
          .map((e) => NextcloudAccount.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      for (final a in accounts) {
        final p = await vault.read('nextcloud-${a.id}');
        if (p != null) _passwords[a.id] = p;
      }
    } catch (_) {}
  }

  Future<void> _save(NextcloudAccount a, String password) async {
    accounts.removeWhere((x) => x.id == a.id);
    accounts.add(a);
    _passwords[a.id] = password;
    await vault.write('nextcloud-${a.id}', password, allowFile: true);
    await prefs.setString('nextcloud-accounts', jsonEncode(accounts.map((x) => x.toJson()).toList()));
  }

  Future<void> forget(String accountId) async {
    accounts.removeWhere((x) => x.id == accountId);
    _passwords.remove(accountId);
    await vault.delete('nextcloud-$accountId');
    await prefs.setString('nextcloud-accounts', jsonEncode(accounts.map((x) => x.toJson()).toList()));
  }

  /// Authentication headers for a URL of a known server, otherwise null.
  Map<String, String>? headersFor(String url) {
    for (final a in accounts) {
      if (!a.covers(url)) continue;
      final p = _passwords[a.id];
      if (p == null) continue;
      return {'Authorization': 'Basic ${base64Encode(utf8.encode('${a.login}:$p'))}', 'OCS-APIRequest': 'true'};
    }
    return null;
  }

  bool owns(String url) => headersFor(url) != null;

  /// A Nextcloud folder whose account has no password any more (for example, kept in memory only
  /// by Player 1.11 and older on Linux without a keyring): the connection must be made again.
  bool needsSignIn(String url) => accountFor(url) == null || headersFor(url) == null;

  NextcloudAccount? accountFor(String url) => accounts.where((a) => a.covers(url)).firstOrNull;

  /// Contents of a folder (PROPFIND request, one level only). Null if the server does not respond.
  Future<List<FolderEntry>?> list(String dirUrl) async {
    final url = dirUrl.endsWith('/') ? dirUrl : '$dirUrl/';
    try {
      final req = http.Request('PROPFIND', Uri.parse(url))
        ..headers.addAll({...?headersFor(url), 'Depth': '1', 'Content-Type': 'application/xml'})
        ..body = '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>';
      final res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 30)));
      if (res.statusCode != 207) return null;
      final doc = XmlDocument.parse(utf8.decode(res.bodyBytes, allowMalformed: true));
      final self = Uri.decodeFull(Uri.parse(url).path).replaceAll(RegExp(r'/$'), '');
      final out = <FolderEntry>[];
      for (final r in doc.findAllElements('response', namespace: 'DAV:')) {
        final href = Uri.decodeFull(r.findElements('href', namespace: 'DAV:').firstOrNull?.innerText ?? '').replaceAll(RegExp(r'/$'), '');
        if (href.isEmpty || href == self) continue;
        final name = href.split('/').last;
        if (name.startsWith('.')) continue;
        final isDir = r.findAllElements('collection', namespace: 'DAV:').isNotEmpty;
        final e = FolderEntry(name, isDir);
        if (e.isDir || e.isAudio || e.isImage) out.add(e);
      }
      out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return out;
    } catch (_) {
      return null;
    }
  }

  static String? normalize(String server) {
    var s = server.trim();
    if (s.isEmpty) return null;
    if (!s.toLowerCase().startsWith('http')) s = 'https://$s';
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith('/index.php')) s = s.substring(0, s.length - 10);
    return Uri.tryParse(s)?.host.isNotEmpty == true ? s : null;
  }

  /// Step 1: Nextcloud gives a URL to open in the browser and a token to wait for the answer.
  Future<(Uri login, Uri poll, String token)> startLogin(String server) async {
    final res = await http.post(Uri.parse('$server/index.php/login/v2'), headers: {'User-Agent': 'Player'}).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw Exception(tr.ncNoServer);
    final j = jsonDecode(res.body) as Map;
    final poll = j['poll'] as Map;
    return (Uri.parse(j['login'] as String), Uri.parse(poll['endpoint'] as String), poll['token'] as String);
  }

  /// Step 2: we wait for the sign-in to be confirmed (20 minutes at most).
  Future<NextcloudAccount> waitForLogin(Uri poll, String token, bool Function() cancelled) async {
    final deadline = DateTime.now().add(const Duration(minutes: 20));
    while (DateTime.now().isBefore(deadline) && !cancelled()) {
      try {
        final res = await http.post(poll, body: {'token': token}).timeout(const Duration(seconds: 20));
        if (res.statusCode == 200) {
          final j = jsonDecode(res.body) as Map;
          final server = normalize(j['server'] as String)!;
          final login = j['loginName'] as String;
          final password = j['appPassword'] as String;
          final id = await _userId(server, login, password) ?? login;
          final a = NextcloudAccount(server, login, id);
          await _save(a, password);
          return a;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    throw Exception(tr.ncTimeout);
  }

  /// The WebDAV user ID can differ from the login name (sign-in by email).
  Future<String?> _userId(String server, String login, String password) async {
    try {
      final res = await http.get(Uri.parse('$server/ocs/v1.php/cloud/user?format=json'), headers: {
        'Authorization': 'Basic ${base64Encode(utf8.encode('$login:$password'))}',
        'OCS-APIRequest': 'true',
      });
      return ((jsonDecode(res.body) as Map)['ocs']['data'] as Map)['id'] as String?;
    } catch (_) {
      return null;
    }
  }
}

// MARK: Screens

void openNextcloudConnect(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NextcloudConnectPage()));

/// Above a Nextcloud folder whose connection must be made again: says so, with the button to do it.
class NextcloudSignInBanner extends StatelessWidget {
  const NextcloudSignInBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          Icon(Icons.cloud_off, color: scheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(child: Text(tr.ncSignInAgain, style: TextStyle(color: scheme.onErrorContainer))),
          TextButton(onPressed: () => openNextcloudConnect(context), child: Text(tr.ncReconnect)),
        ]),
      ),
    );
  }
}

class NextcloudConnectPage extends StatefulWidget {
  const NextcloudConnectPage({super.key});

  @override
  State<NextcloudConnectPage> createState() => _NextcloudConnectPageState();
}

class _NextcloudConnectPageState extends State<NextcloudConnectPage> {
  late final _server = TextEditingController(text: prefs.getString('nextcloud-last-server') ?? '');
  String? _error;
  bool _waiting = false;
  bool _cancelled = false;

  @override
  void dispose() {
    _cancelled = true;
    _server.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final s = Nextcloud.normalize(_server.text);
    if (s == null) return;
    prefs.setString('nextcloud-last-server', _server.text);
    setState(() {
      _error = null;
      _waiting = true;
    });
    try {
      // Folders whose connection had to be made again (password lost), noted before signing in.
      final lost = folders.roots.where((r) => FolderLibrary.isRemote(r) && nextcloud.needsSignIn(r)).toList();
      final (login, poll, token) = await nextcloud.startLogin(s);
      await openLink(login);
      final account = await nextcloud.waitForLogin(poll, token, () => _cancelled);
      if (!mounted) return;
      // Connection made again for those folders: they are read again, no need to choose a folder.
      final known = lost.where(account.covers).toList();
      if (known.isNotEmpty) {
        folders.markRemoteStale(account.covers);
        for (final r in known) {
          unawaited(folders.list(r, refresh: true));
        }
        Navigator.of(context).pop();
        return;
      }
      final chosen = await Navigator.of(context).push<String>(
          MaterialPageRoute(builder: (_) => NextcloudPicker(url: account.davRoot, title: Uri.parse(account.server).host)));
      if (chosen != null) {
        await folders.addRoot(chosen);
        if (mounted) Navigator.of(context).pop();
      } else if (mounted) {
        setState(() => _waiting = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _waiting = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Nextcloud')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: _waiting
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 20),
                    Text(tr.ncValidate, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(tr.ncValidateHelp,
                        textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                  ])
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 96,
                      height: 96,
                      decoration: const BoxDecoration(
                          shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF0082C9), Color(0xFF2EBFF2)])),
                      child: const Icon(Icons.cloud, color: Colors.white, size: 44),
                    ),
                    const SizedBox(height: 20),
                    Text(tr.ncTitle, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(tr.ncHelp,
                        textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _server,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: InputDecoration(hintText: tr.ncServerHint, border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.link)),
                      onSubmitted: (_) => _connect(),
                    ),
                    if (_error != null)
                      Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: scheme.error))),
                    const SizedBox(height: 20),
                    SizedBox(width: double.infinity, height: 50, child: FilledButton(onPressed: _connect, child: Text(tr.continueButton))),
                  ]),
          ),
        ),
      ),
    );
  }
}

/// Choice of the music folder on Nextcloud, folder by folder.
class NextcloudPicker extends StatefulWidget {
  const NextcloudPicker({super.key, required this.url, required this.title});
  final String url, title;

  @override
  State<NextcloudPicker> createState() => _NextcloudPickerState();
}

class _NextcloudPickerState extends State<NextcloudPicker> {
  List<FolderEntry>? _entries;

  @override
  void initState() {
    super.initState();
    nextcloud.list(widget.url).then((l) => mounted ? setState(() => _entries = l ?? []) : null);
  }

  @override
  Widget build(BuildContext context) {
    final dirs = (_entries ?? []).where((e) => e.isDir).toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(children: [
        ListTile(
          leading: const Icon(Icons.check_circle),
          title: Text(tr.chooseNamed(widget.title), style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(tr.ncFolderHelp),
          onTap: () => Navigator.of(context).pop(widget.url),
        ),
        const Divider(),
        if (_entries == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        for (final d in dirs)
          ListTile(
            leading: const Icon(Icons.folder),
            title: Text(d.name),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final chosen = await Navigator.of(context).push<String>(MaterialPageRoute(
                  builder: (_) => NextcloudPicker(url: '${widget.url}/${Uri.encodeComponent(d.name)}', title: d.name)));
              if (chosen != null && context.mounted) Navigator.of(context).pop(chosen);
            },
          ),
      ]),
    );
  }
}
