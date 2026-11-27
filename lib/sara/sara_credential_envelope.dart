import 'dart:math';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:fast_rsa/fast_rsa.dart' as fast_rsa;

/// Device-side hybrid encryption for Sara's one-time login credential handoff.
///
/// This class deliberately does not perform HTTP requests. The authenticated
/// Worker intake/dispatch endpoint must exist and be reviewed before envelopes
/// can be submitted or browser actions can be enabled.
class SaraCredentialEnvelope {
  SaraCredentialEnvelope._();

  static const int maxTtlSeconds = 90;
  static const int maxUsernameBytes = 256;
  static const int maxPasswordBytes = 1024;
  static const int maxPayloadBytes = 2048;
  static const String algorithm = 'RSA-OAEP-256+AES-256-GCM';

  static final AesGcm _aes = AesGcm.with256bits();

  /// Verifies the key identifier against the SHA-256 fingerprint of the DER
  /// SubjectPublicKeyInfo encoded in [publicKeyPem].
  static String fingerprintSpki(String publicKeyPem) {
    const begin = '-----BEGIN PUBLIC KEY-----';
    const end = '-----END PUBLIC KEY-----';
    final start = publicKeyPem.indexOf(begin);
    final finish = publicKeyPem.indexOf(end);
    if (start < 0 || finish <= start) {
      throw const FormatException('La clave pública del servidor no es válida.');
    }
    final encoded = publicKeyPem.substring(start + begin.length, finish)
        .replaceAll(RegExp(r'\s'), '');
    final der = base64.decode(encoded);
    return crypto.sha256.convert(der).toString();
  }

  /// Encrypts credentials entirely on-device. The returned envelope contains
  /// ciphertext only; username/password are never sent by this class.
  static Future<Map<String, dynamic>> encrypt({
    required String username,
    required String password,
    required String publicKeyPem,
    required String keyId,
    required String ownerUid,
    required String taskId,
    required String origin,
    required String actionId,
    int? nowSeconds,
  }) async {
    if (keyId.isEmpty || fingerprintSpki(publicKeyPem) != keyId) {
      throw StateError('La huella de la clave pública no coincide.');
    }
    if (username.trim().isEmpty || password.isEmpty ||
        utf8.encode(username).length > maxUsernameBytes ||
        utf8.encode(password).length > maxPasswordBytes) {
      throw ArgumentError('Las credenciales no cumplen los límites permitidos.');
    }
    if (ownerUid.isEmpty || ownerUid.length > 128 || !_isUuid(taskId) || !_isUuid(actionId) ||
        !_isHttpsOrigin(origin)) {
      throw ArgumentError('El alcance de la autorización no es válido.');
    }

    final issuedAt = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresAt = issuedAt + maxTtlSeconds;
    final payload = Uint8List.fromList(utf8.encode(jsonEncode({
      'username': username,
      'password': password,
    })));
    if (payload.length > maxPayloadBytes) {
      payload.fillRange(0, payload.length, 0);
      throw ArgumentError('El contenido supera el tamaño permitido.');
    }

    final rng = Random.secure();
    final aesKeyBytes = Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(12, (_) => rng.nextInt(256)),
    );
    final aad = utf8.encode([
      '1', keyId, ownerUid, taskId, origin, actionId,
      '$issuedAt', '$expiresAt',
    ].join('\n'));

    SecretBox? secretBox;
    Uint8List? wrappedKey;
    try {
      secretBox = await _aes.encrypt(
        payload,
        secretKey: SecretKey(aesKeyBytes),
        nonce: nonce,
        aad: aad,
      );
      wrappedKey = await fast_rsa.RSA.encryptOAEPBytes(
        aesKeyBytes,
        '',
        fast_rsa.Hash.SHA256,
        publicKeyPem,
      );
      return {
        'version': 1,
        'key_id': keyId,
        'owner_uid': ownerUid,
        'task_id': taskId,
        'origin': origin,
        'action_id': actionId,
        'issued_at': issuedAt,
        'expires_at': expiresAt,
        'wrapped_key': _base64Url(wrappedKey),
        'iv': _base64Url(nonce),
        'ciphertext': _base64Url(secretBox.cipherText),
        'tag': _base64Url(secretBox.mac.bytes),
      };
    } finally {
      payload.fillRange(0, payload.length, 0);
      aesKeyBytes.fillRange(0, aesKeyBytes.length, 0);
      nonce.fillRange(0, nonce.length, 0);
      wrappedKey?.fillRange(0, wrappedKey.length, 0);
      secretBox?.cipherText.fillRange(0, secretBox.cipherText.length, 0);
      secretBox?.mac.bytes.fillRange(0, secretBox.mac.bytes.length, 0);
    }
  }

  static String _base64Url(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static bool _isUuid(String value) => RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        caseSensitive: false,
      ).hasMatch(value);

  static bool _isHttpsOrigin(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
        uri.origin == value && uri.userInfo.isEmpty &&
        !uri.hasQuery && !uri.hasFragment;
  }
}
