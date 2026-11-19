import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores only the random vault master key in OS-protected secure storage.
/// Android uses encrypted shared preferences backed by Android Keystore;
/// iOS uses Keychain with this-device-only accessibility.
class SaraVaultLocalKeyStore {
  SaraVaultLocalKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(
          aOptions: AndroidOptions(
            encryptedSharedPreferences: true,
            resetOnError: true,
          ),
          iOptions: IOSOptions(
            accessibility: KeychainAccessibility.unlocked_this_device,
          ),
        );

  static const int _keyLength = 32;
  static const String _prefix = 'sara.vault.master_key.v1.';
  final FlutterSecureStorage _storage;

  String _storageKey(String ownerUid) {
    if (ownerUid.isEmpty || ownerUid.length > 128) {
      throw ArgumentError.value(ownerUid, 'ownerUid');
    }
    return '$_prefix${base64Url.encode(utf8.encode(ownerUid)).replaceAll('=', '')}';
  }

  Future<void> save({
    required String ownerUid,
    required Uint8List masterKey,
  }) async {
    if (masterKey.length != _keyLength) {
      throw ArgumentError.value(masterKey.length, 'masterKey.length');
    }
    await _storage.write(
      key: _storageKey(ownerUid),
      value: base64Url.encode(masterKey).replaceAll('=', ''),
    );
  }

  Future<Uint8List?> load({required String ownerUid}) async {
    final encoded = await _storage.read(key: _storageKey(ownerUid));
    if (encoded == null) return null;
    try {
      final key = Uint8List.fromList(base64Url.decode(base64Url.normalize(encoded)));
      if (key.length != _keyLength) {
        key.fillRange(0, key.length, 0);
        throw const FormatException('La clave local de Sara no es válida.');
      }
      return key;
    } on FormatException {
      await delete(ownerUid: ownerUid);
      rethrow;
    }
  }

  Future<void> delete({required String ownerUid}) =>
      _storage.delete(key: _storageKey(ownerUid));
}
