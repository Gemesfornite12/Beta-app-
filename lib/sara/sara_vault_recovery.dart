import 'dart:math';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Client-side recovery wrapper for Sara's random vault master key.
///
/// The recovery phrase is generated on-device and must be shown once to the
/// user. The server stores only [envelope], never the phrase or master key.
class SaraVaultRecovery {
  SaraVaultRecovery._();

  static const int version = 1;
  static const int iterations = 600000;
  static const int masterKeyBytes = 32;
  static const int saltBytes = 16;
  static const int nonceBytes = 12;
  static const String kdfName = 'PBKDF2-SHA256';

  static final Pbkdf2 _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: iterations,
    bits: 256,
  );
  static final AesGcm _aes = AesGcm.with256bits();

  /// Creates a fresh vault master key and one-time recovery phrase.
  /// Persist the returned master key using Android Keystore / iOS Keychain.
  /// Display recoveryPhrase once and require the user to confirm it was saved.
  static Future<({String recoveryPhrase, Uint8List masterKey, Map<String, dynamic> envelope})>
      create({required String ownerUid}) async {
    if (ownerUid.isEmpty) throw ArgumentError.value(ownerUid, 'ownerUid');
    final random = Random.secure();
    final masterKey = Uint8List.fromList(
      List<int>.generate(masterKeyBytes, (_) => random.nextInt(256)),
    );
    final phraseBytes = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    final recoveryPhrase = base64Url.encode(phraseBytes).replaceAll('=', '');
    final salt = Uint8List.fromList(
      List<int>.generate(saltBytes, (_) => random.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(nonceBytes, (_) => random.nextInt(256)),
    );

    try {
      final wrappingKey = await _kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(recoveryPhrase)),
        nonce: salt,
      );
      final box = await _aes.encrypt(
        masterKey,
        secretKey: wrappingKey,
        nonce: nonce,
        aad: _aad(ownerUid),
      );
      final combined = Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
      return (
        recoveryPhrase: recoveryPhrase,
        masterKey: masterKey,
        envelope: {
          'version': version,
          'kdf': kdfName,
          'iterations': iterations,
          'salt': _b64(salt),
          'iv': _b64(nonce),
          'ciphertext': _b64(combined),
        },
      );
    } catch (_) {
      masterKey.fillRange(0, masterKey.length, 0);
      rethrow;
    } finally {
      phraseBytes.fillRange(0, phraseBytes.length, 0);
      salt.fillRange(0, salt.length, 0);
      nonce.fillRange(0, nonce.length, 0);
    }
  }

  /// Restores the vault master key on a replacement device.
  static Future<Uint8List> restore({
    required String ownerUid,
    required String recoveryPhrase,
    required Map<String, dynamic> envelope,
  }) async {
    if (ownerUid.isEmpty ||
        envelope['version'] != version ||
        envelope['kdf'] != kdfName ||
        envelope['iterations'] != iterations) {
      throw const FormatException('El formato de recuperación no es compatible.');
    }
    final salt = _decode(envelope['salt'], saltBytes);
    final nonce = _decode(envelope['iv'], nonceBytes);
    final combined = _decode(envelope['ciphertext'], 48);
    if (combined.length < 48) {
      throw const FormatException('El sobre de recuperación está incompleto.');
    }
    final cipherText = combined.sublist(0, combined.length - 16);
    final tag = combined.sublist(combined.length - 16);
    try {
      final wrappingKey = await _kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(recoveryPhrase)),
        nonce: salt,
      );
      final clear = await _aes.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(tag)),
        secretKey: wrappingKey,
        aad: _aad(ownerUid),
      );
      if (clear.length != masterKeyBytes) {
        throw const FormatException('La clave de bóveda recuperada no es válida.');
      }
      return Uint8List.fromList(clear);
    } finally {
      salt.fillRange(0, salt.length, 0);
      nonce.fillRange(0, nonce.length, 0);
      combined.fillRange(0, combined.length, 0);
      cipherText.fillRange(0, cipherText.length, 0);
      tag.fillRange(0, tag.length, 0);
    }
  }

  static List<int> _aad(String uid) => utf8.encode('sara-vault-recovery:v1:$uid');

  static String _b64(List<int> value) =>
      base64Url.encode(value).replaceAll('=', '');

  static Uint8List _decode(dynamic value, int minLength) {
    if (value is! String || value.isEmpty || value.length > 12000 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) {
      throw const FormatException('El sobre de recuperación contiene datos inválidos.');
    }
    final normalized = base64Url.normalize(value);
    final bytes = Uint8List.fromList(base64Url.decode(normalized));
    if (bytes.length < minLength) {
      throw const FormatException('El sobre de recuperación está incompleto.');
    }
    return bytes;
  }
}
