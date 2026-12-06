// Coffre des mots de passe (Nextcloud, Subsonic) : le trousseau du système, par flutter_secure_storage.
// Sous Linux, ce module arrête l'app entière (erreur C++ qu'on ne peut pas rattraper en Dart) quand aucun
// trousseau n'est joignable : pas de bus de session D-Bus, ou snap sans l'accès « password-manager-service »
// (que le Snap Store ne branche pas tout seul). On vérifie donc avant de s'en servir ; sinon les mots de
// passe ne sont gardés que jusqu'à la fermeture de Player.

import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final vault = Vault();

class Vault {
  static const _storage = FlutterSecureStorage();
  Future<bool>? _usable;

  /// Faux si le trousseau n'est pas joignable (Linux seulement).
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
