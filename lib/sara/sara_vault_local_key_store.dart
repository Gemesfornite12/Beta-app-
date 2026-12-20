import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the vault master key in Android Keystore-backed storage / iOS Keychain.
class SaraVaultLocalKeyStore {
  SaraVaultLocalKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(
          aOptions: AndroidOptions(
            encryptedSharedPreferences: true,
            migrateOnAlgorithmChange: true,
            migrateWithBackup: true,
            resetOnError: false,
          ),
          iOptions: IOSOptions(
            accessibility: KeychainAccessibility.unlocked_this_device,
          ),
        );

  static const int _keyLength = 32;
  static const String _prefix = 'sara.vault.master_key.v1.';
  static const String _devicePrefix = 'sara.vault.device_id.v1.';
  final FlutterSecureStorage _storage;

  String _storageKey(String ownerUid) {
    if (ownerUid.isEmpty || ownerUid.length > 128) {
      throw ArgumentError.value(ownerUid, 'ownerUid');
    }
    final encodedUid = base64Url.encode(utf8.encode(ownerUid)).replaceAll('=', '');
    return _prefix + encodedUid;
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

  Future<String> getOrCreateDeviceId({required String ownerUid}) async {
    if (ownerUid.isEmpty || ownerUid.length > 128) {
      throw ArgumentError.value(ownerUid, 'ownerUid');
    }
    final encodedUid = base64Url.encode(utf8.encode(ownerUid)).replaceAll('=', '');
    final storageKey = _devicePrefix + encodedUid;
    final existing = await _storage.read(key: storageKey);
    if (existing != null &&
        RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          caseSensitive: false).hasMatch(existing)) {
      return existing;
    }
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    final id = '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    await _storage.write(key: storageKey, value: id);
    return id;
  }

  Future<void> forgetDeviceId({required String ownerUid}) async {
    final encodedUid = base64Url.encode(utf8.encode(ownerUid)).replaceAll('=', '');
    await _storage.delete(key: _devicePrefix + encodedUid);
  }
}
