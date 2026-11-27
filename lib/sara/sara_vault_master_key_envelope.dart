import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fast_rsa/fast_rsa.dart' as fast_rsa;

/// Wraps the already-unlocked vault master key to one ephemeral E2B session
/// public key. This does not decrypt a vault item or expose its plaintext.
class SaraVaultMasterKeyEnvelope {
  SaraVaultMasterKeyEnvelope._();

  static const int maxTtlSeconds = 90;
  static const String algorithm = 'RSA-OAEP-256';

  static String fingerprintSpki(String publicKeyPem) {
    const begin = '-----BEGIN PUBLIC KEY-----';
    const end = '-----END PUBLIC KEY-----';
    final start = publicKeyPem.indexOf(begin);
    final finish = publicKeyPem.indexOf(end);
    if (start < 0 || finish <= start) {
      throw const FormatException('La clave pública efímera de E2B no es válida.');
    }
    final encoded = publicKeyPem.substring(start + begin.length, finish)
        .replaceAll(RegExp(r'\s'), '');
    final der = base64.decode(encoded);
    return crypto.sha256.convert(der).toString();
  }

  static String oaepLabel({
    required String keyId,
    required String ownerUid,
    required String deviceId,
    required String taskId,
    required String itemId,
    required String origin,
    required String sessionId,
    required int issuedAt,
    required int expiresAt,
  }) => [
    'sara-vault-master-key:v1', keyId, ownerUid, deviceId,
    taskId, itemId, origin, sessionId, '$issuedAt', '$expiresAt',
  ].join('\n');

  static Future<Map<String, dynamic>> wrap({
    required Uint8List masterKey,
    required String publicKeyPem,
    required String keyId,
    required String ownerUid,
    required String deviceId,
    required String taskId,
    required String itemId,
    required String origin,
    required String sessionId,
    int? nowSeconds,
  }) async {
    if (masterKey.length != 32 ||
        ownerUid.isEmpty || ownerUid.length > 128 ||
        !_isUuid(deviceId) || !_isUuid(taskId) ||
        !_isUuid(itemId) || !_isUuid(sessionId) ||
        !_isHttpsOrigin(origin) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(keyId) ||
        fingerprintSpki(publicKeyPem) != keyId) {
      throw ArgumentError('El alcance de la clave maestra para E2B no es válido.');
    }
    final issuedAt = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresAt = issuedAt + maxTtlSeconds;
    final label = oaepLabel(
      keyId: keyId,
      ownerUid: ownerUid,
      deviceId: deviceId,
      taskId: taskId,
      itemId: itemId,
      origin: origin,
      sessionId: sessionId,
      issuedAt: issuedAt,
      expiresAt: expiresAt,
    );
    Uint8List? wrapped;
    try {
      wrapped = await fast_rsa.RSA.encryptOAEPBytes(
        masterKey,
        label,
        fast_rsa.Hash.SHA256,
        publicKeyPem,
      );
      return {
        'version': 1,
        'key_id': keyId,
        'owner_uid': ownerUid,
        'device_id': deviceId,
        'task_id': taskId,
        'item_id': itemId,
        'origin': origin,
        'session_id': sessionId,
        'issued_at': issuedAt,
        'expires_at': expiresAt,
        'wrapped_master_key': _base64Url(wrapped),
      };
    } finally {
      wrapped?.fillRange(0, wrapped.length, 0);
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
