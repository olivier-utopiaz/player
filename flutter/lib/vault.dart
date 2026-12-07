// Password vault (Nextcloud, Subsonic): the system keyring, through flutter_secure_storage.
// On Linux, this module stops the whole app (a C++ error that cannot be caught in Dart) when no
// keyring is reachable: no D-Bus session bus, or a snap without the "password-manager-service" interface
// (which the Snap Store does not connect automatically). So we check before using it; otherwise the
// passwords are only kept until Player is closed.

import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final vault = Vault();

class Vault {
  static const _storage = FlutterSecureStorage();
  Future<bool>? _usable;

  /// False if the keyring is not reachable (Linux only).
  Future<bool> get usable => _usable ??= _check();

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

  Future<String?> read(String key) async => await usable ? _storage.read(key: key) : null;

  Future<void> write(String key, String value) async {
    if (await usable) await _storage.write(key: key, value: value);
  }

  Future<void> delete(String key) async {
    if (await usable) await _storage.delete(key: key);
  }
}
