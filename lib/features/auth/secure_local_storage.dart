import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Minimal key-value seam so unit tests can verify session migration without platform channels.
abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  static const _androidOptions = AndroidOptions(encryptedSharedPreferences: true);
  static const _iosOptions = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );

  final FlutterSecureStorage _storage;

  FlutterSecureKeyValueStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: _androidOptions,
              iOptions: _iosOptions,
            );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Encrypted [LocalStorage] for Supabase JWT sessions backed by Android Keystore / iOS Keychain.
/// Migrates any existing plaintext SharedPreferences session once on startup and wipes the legacy key.
class SecureSupabaseLocalStorage extends LocalStorage {
  final String persistSessionKey;
  final SecureKeyValueStore _secure;
  final Future<String?> Function(String key) _readLegacy;
  final Future<void> Function(String key) _removeLegacy;

  SecureSupabaseLocalStorage({
    required this.persistSessionKey,
    SecureKeyValueStore? secure,
    Future<String?> Function(String key)? readLegacy,
    Future<void> Function(String key)? removeLegacy,
  })  : _secure = secure ?? FlutterSecureKeyValueStore(),
        _readLegacy = readLegacy ?? _defaultReadLegacy,
        _removeLegacy = removeLegacy ?? _defaultRemoveLegacy;

  factory SecureSupabaseLocalStorage.forUrl(String supabaseUrl) {
    final projectRef = Uri.parse(supabaseUrl).host.split('.').first;
    return SecureSupabaseLocalStorage(
      persistSessionKey: 'sb-$projectRef-auth-token',
    );
  }

  static Future<String?> _defaultReadLegacy(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  static Future<void> _defaultRemoveLegacy(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }

  @override
  Future<void> initialize() async {
    if (kIsWeb) return;
    final existing = await _safeRead(persistSessionKey);
    if (existing != null && existing.isNotEmpty) {
      // Ensure any leftover plaintext key is scrubbed even if a prior migration crashed mid-way.
      await _removeLegacy(persistSessionKey);
      return;
    }
    final legacy = await _readLegacy(persistSessionKey);
    if (legacy != null && legacy.isNotEmpty) {
      await _secure.write(persistSessionKey, legacy);
      await _removeLegacy(persistSessionKey);
    }
  }

  @override
  Future<bool> hasAccessToken() async {
    final token = await accessToken();
    return token != null && token.isNotEmpty;
  }

  @override
  Future<String?> accessToken() => _safeRead(persistSessionKey);

  @override
  Future<void> persistSession(String persistSessionString) async {
    await _secure.write(persistSessionKey, persistSessionString);
    await _removeLegacy(persistSessionKey);
  }

  @override
  Future<void> removePersistedSession() async {
    try {
      await _secure.delete(persistSessionKey);
    } catch (_) {}
    await _removeLegacy(persistSessionKey);
  }

  /// Keystore keys can be invalidated after OS restore or biometric reset; clear corrupted entry safely.
  Future<String?> _safeRead(String key) async {
    try {
      return await _secure.read(key);
    } catch (_) {
      try {
        await _secure.delete(key);
      } catch (_) {}
      return null;
    }
  }
}

/// Encrypted [GotrueAsyncStorage] for OAuth PKCE code verifiers.
class SecureGotrueAsyncStorage extends GotrueAsyncStorage {
  final SecureKeyValueStore _secure;

  SecureGotrueAsyncStorage([SecureKeyValueStore? secure])
      : _secure = secure ?? FlutterSecureKeyValueStore();

  @override
  Future<String?> getItem({required String key}) async {
    try {
      return await _secure.read(key);
    } catch (_) {
      try {
        await _secure.delete(key);
      } catch (_) {}
      return null;
    }
  }

  @override
  Future<void> removeItem({required String key}) async {
    try {
      await _secure.delete(key);
    } catch (_) {}
  }

  @override
  Future<void> setItem({required String key, required String value}) =>
      _secure.write(key, value);
}
