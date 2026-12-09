// Password vault (Nextcloud, Subsonic): the system keyring, through flutter_secure_storage.
// On Linux, this module stops the whole app (a C++ error that cannot be caught in Dart) when no
// keyring is reachable: no D-Bus session bus, or a snap without the "password-manager-service" interface
// (which the Snap Store does not connect automatically). So we check before using it.
//
// Without a reachable keyring, the secrets go to a private file instead (secrets.json in the app's
// own data folder, readable by the user only: mode 600), but only for secrets that are safe to
// keep that way: Nextcloud app passwords, which Nextcloud creates for Player alone and which can be
// revoked from its security settings at any time. A password typed by the user (Subsonic) is never
// written there: without a keyring, it is only kept until Player is closed. Before 1.12, Nextcloud
// app passwords were also only kept in memory, so Nextcloud was "lost" each time Player was closed.
// As soon as the keyring becomes reachable (snap interface connected), file entries move into it.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

final vault = Vault();

class Vault {
  static const _storage = FlutterSecureStorage();
  Future<bool>? _usable;

  /// False if the keyring is not reachable (Linux only).
  Future<bool> get usable => _usable ??= _check();

  /// True when at least one secret is kept in the private file, not in the keyring.
  bool usingFile = false;

  static Future<bool> _check() async {
    if (!Platform.isLinux) return true;
    final env = Platform.environment;
    final runtime = env['XDG_RUNTIME_DIR'] ?? '';
    final bus = (env['DBUS_SESSION_BUS_ADDRESS'] ?? '').isNotEmpty || (runtime.isNotEmpty && File('$runtime/bus').existsSync());
    if (!bus) return false;
    if (env.containsKey('SNAP')) {
      try {
        final r = await Process.run('snapctl', ['is-connected', 'password-manager-service']);
        return r.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  // MARK: Private file (Linux without keyring)

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}secrets.json');
  }

  Future<Map<String, String>> _readFile() async {
    try {
      final f = await _file();
      if (!await f.exists()) return {};
      return Map<String, String>.from(jsonDecode(await f.readAsString()) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeFile(Map<String, String> all) async {
    final f = await _file();
    if (all.isEmpty) {
      if (await f.exists()) await f.delete();
      usingFile = false;
      return;
    }
    await f.parent.create(recursive: true);
    // The file is created empty and restricted to the user BEFORE the secrets are written into it,
    // then replaced in one step (rename), so it is never readable by others, even for an instant.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString('');
    var restricted = false;
    try {
      restricted = (await Process.run('chmod', ['600', tmp.path])).exitCode == 0;
    } catch (_) {}
    if (!restricted) {
      // Could not restrict the file: no secret is written, and the old file is removed so that a
      // forgotten password never stays on disk (the connection will have to be made again).
      await tmp.delete();
      if (await f.exists()) await f.delete();
      usingFile = false;
      return;
    }
    await tmp.writeAsString(jsonEncode(all), flush: true);
    await tmp.rename(f.path);
    usingFile = true;
  }

  // MARK: Public API

  Future<String?> read(String key) async {
    if (!Platform.isLinux) return _storage.read(key: key);
    final file = await _readFile();
    usingFile = file.isNotEmpty;
    if (!await usable) return file[key];
    final fromFile = file.remove(key);
    if (fromFile != null) {
      // The keyring is now reachable: the secret moves into it, and leaves the file.
      try {
        await _storage.write(key: key, value: fromFile);
        await _writeFile(file);
      } catch (_) {}
      return fromFile;
    }
    return _storage.read(key: key);
  }

  /// [allowFile]: without a keyring, the secret may go to the private file (revocable app passwords only).
  Future<void> write(String key, String value, {bool allowFile = false}) async {
    if (await usable) {
      await _storage.write(key: key, value: value);
      if (Platform.isLinux) {
        final file = await _readFile();
        if (file.remove(key) != null) await _writeFile(file);
      }
      return;
    }
    if (!Platform.isLinux || !allowFile) return;
    final file = await _readFile();
    file[key] = value;
    await _writeFile(file);
  }

  Future<void> delete(String key) async {
    if (await usable) await _storage.delete(key: key);
    if (!Platform.isLinux) return;
    final file = await _readFile();
    if (file.remove(key) != null) await _writeFile(file);
  }
}
