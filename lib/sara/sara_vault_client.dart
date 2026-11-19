import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'sara_vault_local_key_store.dart';
import 'sara_vault_recovery.dart';

enum SaraVaultItemKind { webPassword, apiToken }

@immutable
class SaraVaultSecret {
  const SaraVaultSecret({
    required this.id,
    required this.kind,
    required this.label,
    this.origin,
    this.provider,
    this.username,
  });

  final String id;
  final SaraVaultItemKind kind;
  final String label;
  final String? origin;
  final String? provider;
  final String? username;
}

class SaraVaultRecoverySetup {
  SaraVaultRecoverySetup({
    required this.ownerUid,
    required this.recoveryCode,
    required this.masterKey,
    required this.envelope,
  });

  final String ownerUid;
  final String recoveryCode;
  final Uint8List masterKey;
  final Map<String, dynamic> envelope;

  void clear() => masterKey.fillRange(0, masterKey.length, 0);
}

/// Sara's encrypted vault client. Plaintext credential data is encrypted
/// locally; the Worker receives only AES-GCM ciphertext and metadata-free IDs.
class SaraVaultClient {
  SaraVaultClient({
    FirebaseAuth? auth,
    SaraVaultLocalKeyStore? localKeyStore,
    http.Client? httpClient,
    Uri? baseUri,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _local = localKeyStore ?? SaraVaultLocalKeyStore(),
        _http = httpClient ?? http.Client(),
        _baseUri = baseUri ?? Uri.parse(stagingApiBaseUrl) {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ||
        _baseUri.port != 443 ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw ArgumentError('Sara Vault solo permite el Worker HTTPS de staging.');
    }
  }

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  static const int _maxSecretLength = 8192;
  static final AesGcm _aes = AesGcm.with256bits();

  final FirebaseAuth _auth;
  final SaraVaultLocalKeyStore _local;
  final http.Client _http;
  final Uri _baseUri;

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar la bóveda de Sara.');
    return user.uid;
  }

  Future<String> _deviceId() => _local.getOrCreateDeviceId(ownerUid: _uid);

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool includeDevice = true,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar la bóveda de Sara.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty || _auth.currentUser?.uid != user.uid) {
      throw StateError('No se pudo validar la sesión de Sara.');
    }
    final headers = <String, String>{
      'authorization': 'Bearer $token',
      'accept': 'application/json',
      if (body != null) 'content-type': 'application/json',
      if (includeDevice) 'x-sara-device-id': await _deviceId(),
    };
    final uri = _baseUri.replace(path: path);
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final streamed = await _http.send(request).timeout(const Duration(seconds: 20));
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Never surface response bodies: server errors must not echo secrets.
      throw StateError('La bóveda de Sara respondió HTTP ${response.statusCode}.');
    }
    if (response.body.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Respuesta inválida de la bóveda de Sara.');
    }
    return decoded;
  }

  void close() => _http.close();

  Future<bool> hasLocalKey() async {
    final key = await _local.load(ownerUid: _uid);
    if (key == null) return false;
    key.fillRange(0, key.length, 0);
    return true;
  }

  Future<void> registerCurrentDevice({
    required String platform,
    String label = 'Dispositivo Sara',
  }) async {
    if (platform != 'android' && platform != 'ios') {
      throw ArgumentError.value(platform, 'platform');
    }
    var id = await _deviceId();
    try {
      await _request(
        '/v1/vault/devices',
        method: 'POST',
        includeDevice: false,
        body: {'device_id': id, 'platform': platform, 'label': label},
      );
    } on StateError catch (error) {
      if (!error.toString().contains('HTTP 409')) rethrow;
      await _local.delete(ownerUid: _uid);
      await _local.forgetDeviceId(ownerUid: _uid);
      id = await _deviceId();
      await _request(
        '/v1/vault/devices',
        method: 'POST',
        includeDevice: false,
        body: {'device_id': id, 'platform': platform, 'label': label},
      );
    }
  }

  Future<SaraVaultRecoverySetup> prepareRecoverySetup({required String platform}) async {
    await registerCurrentDevice(platform: platform);
    final existing = await _request('/v1/vault/recovery');
    if (existing['configured'] == true) {
      throw StateError('Esta cuenta ya tiene una bóveda. Usa Recuperar bóveda para abrirla.');
    }
    final created = await SaraVaultRecovery.create(ownerUid: _uid);
    return SaraVaultRecoverySetup(
      ownerUid: _uid,
      recoveryCode: created.recoveryPhrase,
      masterKey: created.masterKey,
      envelope: created.envelope,
    );
  }

  /// Call only after the UI has shown the recovery code and the user has
  /// re-entered it correctly. The server stores only the encrypted envelope.
  Future<void> activateRecoverySetup(
    SaraVaultRecoverySetup setup, {
    required String confirmation,
    required String platform,
  }) async {
    if (setup.ownerUid != _uid) {
      throw StateError('La recuperación pertenece a otra cuenta.');
    }
    if (confirmation != setup.recoveryCode) {
      throw StateError('Confirma exactamente el código de recuperación.');
    }
    await registerCurrentDevice(platform: platform);
    await _request('/v1/vault/recovery', method: 'PUT', body: setup.envelope);
    await _local.save(ownerUid: _uid, masterKey: setup.masterKey);
  }

  Future<void> restoreOnThisDevice({
    required String recoveryCode,
    required String platform,
  }) async {
    await registerCurrentDevice(platform: platform);
    final result = await _request('/v1/vault/recovery');
    if (result['configured'] != true || result['envelope'] is! Map<String, dynamic>) {
      throw StateError('Esta cuenta todavía no tiene una copia de recuperación.');
    }
    final key = await SaraVaultRecovery.restore(
      ownerUid: _uid,
      recoveryPhrase: recoveryCode,
      envelope: Map<String, dynamic>.from(result['envelope'] as Map),
    );
    try {
      await _local.save(ownerUid: _uid, masterKey: key);
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  Future<List<Map<String, dynamic>>> listDevices() async {
    final result = await _request('/v1/vault/devices');
    final values = result['devices'];
    if (values is! List) return const [];
    return values.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> revokeDevice(String deviceId) async {
    await _request('/v1/vault/devices/$deviceId', method: 'DELETE');
  }

  Future<List<Map<String, dynamic>>> listPendingAuthorizations() async {
    final result = await _request('/v1/vault/authorizations/pending');
    final values = result['authorizations'];
    if (values is! List) return const [];
    return values.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> decideAuthorization(String authorizationId, {required bool approve}) async {
    if (!RegExp(r'^[0-9a-fA-F-]{36}
    String? itemId,
    required SaraVaultItemKind kind,
    required String label,
    required String secret,
    String? origin,
    String? provider,
    String? username,
  }) async {
    final id = itemId ?? _newUuid();
    if (label.trim().isEmpty || label.length > 120) {
      throw ArgumentError.value(label, 'label');
    }
    if (secret.isEmpty || secret.length > _maxSecretLength) {
      throw ArgumentError('El secreto debe tener entre 1 y 8192 caracteres.');
    }
    if (kind == SaraVaultItemKind.webPassword) {
      final uri = Uri.tryParse(origin ?? '');
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
          uri.userInfo.isNotEmpty || (uri.port != 443 && uri.hasPort)) {
        throw ArgumentError('El origen web debe ser HTTPS y no contener credenciales.');
      }
    } else if ((provider ?? '').trim().isEmpty || provider!.length > 120) {
      throw ArgumentError.value(provider, 'provider');
    }

    final masterKey = await _local.load(ownerUid: _uid);
    if (masterKey == null) throw StateError('La bóveda no está desbloqueada en este dispositivo.');
    try {
      final plaintext = Uint8List.fromList(utf8.encode(jsonEncode({
        'kind': kind.name,
        'label': label.trim(),
        'secret': secret,
        if (origin != null) 'origin': origin,
        if (provider != null) 'provider': provider,
        if (username != null) 'username': username,
      })));
      final nonce = _randomBytes(12);
      try {
        final box = await _aes.encrypt(
          plaintext,
          secretKey: SecretKey(masterKey),
          nonce: nonce,
          aad: _itemAad(_uid, id),
        );
        final combined = Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
        try {
          await _request('/v1/vault/items/$id', method: 'PUT', body: {
            'version': 1,
            'iv': _b64(nonce),
            'ciphertext': _b64(combined),
          });
        } finally {
          combined.fillRange(0, combined.length, 0);
          box.cipherText.fillRange(0, box.cipherText.length, 0);
          box.mac.bytes.fillRange(0, box.mac.bytes.length, 0);
        }
      } finally {
        plaintext.fillRange(0, plaintext.length, 0);
        nonce.fillRange(0, nonce.length, 0);
      }
    } finally {
      masterKey.fillRange(0, masterKey.length, 0);
    }
  }

  Future<List<SaraVaultSecret>> listSecrets() async {
    final masterKey = await _local.load(ownerUid: _uid);
    if (masterKey == null) throw StateError('La bóveda no está desbloqueada en este dispositivo.');
    try {
      final result = await _request('/v1/vault/items');
      final rows = result['items'];
      if (rows is! List) return const [];
      final secrets = <SaraVaultSecret>[];
      for (final raw in rows.whereType<Map>()) {
        final row = Map<String, dynamic>.from(raw);
        final id = row['item_id'];
        if (id is! String || !_isUuid(id) || row['version'] != 1) {
          throw const FormatException('Un registro de la bóveda tiene formato inválido.');
        }
        final nonce = _decode(row['iv'], 12);
        final combined = _decode(row['ciphertext'], 28);
        if (combined.length < 28) {
          throw const FormatException('Un registro cifrado está incompleto.');
        }
        final cipherText = combined.sublist(0, combined.length - 16);
        final tag = combined.sublist(combined.length - 16);
        try {
          final clear = await _aes.decrypt(
            SecretBox(cipherText, nonce: nonce, mac: Mac(tag)),
            secretKey: SecretKey(masterKey),
            aad: _itemAad(_uid, id),
          );
          try {
            final value = jsonDecode(utf8.decode(clear));
            if (value is! Map<String, dynamic>) {
              throw const FormatException('Un registro de la bóveda no es válido.');
            }
            SaraVaultItemKind? kind;
            for (final candidate in SaraVaultItemKind.values) {
              if (candidate.name == value['kind']) kind = candidate;
            }
            if (kind == null || value['secret'] is! String || value['label'] is! String) {
              throw const FormatException('Un registro de la bóveda no es válido.');
            }
            secrets.add(SaraVaultSecret(
              id: id,
              kind: kind,
              label: value['label'] as String,
              origin: value['origin'] as String?,
              provider: value['provider'] as String?,
              username: value['username'] as String?,
            ));
          } finally {
            clear.fillRange(0, clear.length, 0);
          }
        } finally {
          nonce.fillRange(0, nonce.length, 0);
          combined.fillRange(0, combined.length, 0);
          cipherText.fillRange(0, cipherText.length, 0);
          tag.fillRange(0, tag.length, 0);
        }
      }
      return secrets;
    } finally {
      masterKey.fillRange(0, masterKey.length, 0);
    }
  }

  Future<void> deleteSecret(String itemId) async {
    if (!_isUuid(itemId)) throw ArgumentError.value(itemId, 'itemId');
    await _request('/v1/vault/items/$itemId', method: 'DELETE');
  }

  static bool _isUuid(String value) => RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        caseSensitive: false,
      ).hasMatch(value);

  static String _newUuid() {
    final bytes = _randomBytes(16);
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    bytes.fillRange(0, bytes.length, 0);
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(List<int>.generate(length, (_) => random.nextInt(256)));
  }

  static List<int> _itemAad(String uid, String id) =>
      utf8.encode('sara-vault-item:v1:$uid:$id');

  static String _b64(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List _decode(dynamic value, int minimum) {
    if (value is! String || value.isEmpty || value.length > 24000 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) {
      throw const FormatException('Un sobre cifrado de la bóveda no es válido.');
    }
    final bytes = Uint8List.fromList(base64Url.decode(base64Url.normalize(value)));
    if (bytes.length < minimum) {
      bytes.fillRange(0, bytes.length, 0);
      throw const FormatException('Un sobre cifrado de la bóveda está incompleto.');
    }
    return bytes;
  }
}
).hasMatch(authorizationId)) {
      throw ArgumentError.value(authorizationId, 'authorizationId');
    }
    await _request(
      '/v1/vault/authorizations/$authorizationId/${approve ? 'approve' : 'reject'}',
      method: 'POST',
      body: const {},
    );
  }

  Future<void> saveSecret({
    String? itemId,
    required SaraVaultItemKind kind,
    required String label,
    required String secret,
    String? origin,
    String? provider,
    String? username,
  }) async {
    final id = itemId ?? _newUuid();
    if (label.trim().isEmpty || label.length > 120) {
      throw ArgumentError.value(label, 'label');
    }
    if (secret.isEmpty || secret.length > _maxSecretLength) {
      throw ArgumentError('El secreto debe tener entre 1 y 8192 caracteres.');
    }
    if (kind == SaraVaultItemKind.webPassword) {
      final uri = Uri.tryParse(origin ?? '');
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
          uri.userInfo.isNotEmpty || (uri.port != 443 && uri.hasPort)) {
        throw ArgumentError('El origen web debe ser HTTPS y no contener credenciales.');
      }
    } else if ((provider ?? '').trim().isEmpty || provider!.length > 120) {
      throw ArgumentError.value(provider, 'provider');
    }

    final masterKey = await _local.load(ownerUid: _uid);
    if (masterKey == null) throw StateError('La bóveda no está desbloqueada en este dispositivo.');
    try {
      final plaintext = Uint8List.fromList(utf8.encode(jsonEncode({
        'kind': kind.name,
        'label': label.trim(),
        'secret': secret,
        if (origin != null) 'origin': origin,
        if (provider != null) 'provider': provider,
        if (username != null) 'username': username,
      })));
      final nonce = _randomBytes(12);
      try {
        final box = await _aes.encrypt(
          plaintext,
          secretKey: SecretKey(masterKey),
          nonce: nonce,
          aad: _itemAad(_uid, id),
        );
        final combined = Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
        try {
          await _request('/v1/vault/items/$id', method: 'PUT', body: {
            'version': 1,
            'iv': _b64(nonce),
            'ciphertext': _b64(combined),
          });
        } finally {
          combined.fillRange(0, combined.length, 0);
          box.cipherText.fillRange(0, box.cipherText.length, 0);
          box.mac.bytes.fillRange(0, box.mac.bytes.length, 0);
        }
      } finally {
        plaintext.fillRange(0, plaintext.length, 0);
        nonce.fillRange(0, nonce.length, 0);
      }
    } finally {
      masterKey.fillRange(0, masterKey.length, 0);
    }
  }

  Future<List<SaraVaultSecret>> listSecrets() async {
    final masterKey = await _local.load(ownerUid: _uid);
    if (masterKey == null) throw StateError('La bóveda no está desbloqueada en este dispositivo.');
    try {
      final result = await _request('/v1/vault/items');
      final rows = result['items'];
      if (rows is! List) return const [];
      final secrets = <SaraVaultSecret>[];
      for (final raw in rows.whereType<Map>()) {
        final row = Map<String, dynamic>.from(raw);
        final id = row['item_id'];
        if (id is! String || !_isUuid(id) || row['version'] != 1) {
          throw const FormatException('Un registro de la bóveda tiene formato inválido.');
        }
        final nonce = _decode(row['iv'], 12);
        final combined = _decode(row['ciphertext'], 28);
        if (combined.length < 28) {
          throw const FormatException('Un registro cifrado está incompleto.');
        }
        final cipherText = combined.sublist(0, combined.length - 16);
        final tag = combined.sublist(combined.length - 16);
        try {
          final clear = await _aes.decrypt(
            SecretBox(cipherText, nonce: nonce, mac: Mac(tag)),
            secretKey: SecretKey(masterKey),
            aad: _itemAad(_uid, id),
          );
          try {
            final value = jsonDecode(utf8.decode(clear));
            if (value is! Map<String, dynamic>) {
              throw const FormatException('Un registro de la bóveda no es válido.');
            }
            SaraVaultItemKind? kind;
            for (final candidate in SaraVaultItemKind.values) {
              if (candidate.name == value['kind']) kind = candidate;
            }
            if (kind == null || value['secret'] is! String || value['label'] is! String) {
              throw const FormatException('Un registro de la bóveda no es válido.');
            }
            secrets.add(SaraVaultSecret(
              id: id,
              kind: kind,
              label: value['label'] as String,
              origin: value['origin'] as String?,
              provider: value['provider'] as String?,
              username: value['username'] as String?,
            ));
          } finally {
            clear.fillRange(0, clear.length, 0);
          }
        } finally {
          nonce.fillRange(0, nonce.length, 0);
          combined.fillRange(0, combined.length, 0);
          cipherText.fillRange(0, cipherText.length, 0);
          tag.fillRange(0, tag.length, 0);
        }
      }
      return secrets;
    } finally {
      masterKey.fillRange(0, masterKey.length, 0);
    }
  }

  Future<void> deleteSecret(String itemId) async {
    if (!_isUuid(itemId)) throw ArgumentError.value(itemId, 'itemId');
    await _request('/v1/vault/items/$itemId', method: 'DELETE');
  }

  static bool _isUuid(String value) => RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        caseSensitive: false,
      ).hasMatch(value);

  static String _newUuid() {
    final bytes = _randomBytes(16);
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    bytes.fillRange(0, bytes.length, 0);
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(List<int>.generate(length, (_) => random.nextInt(256)));
  }

  static List<int> _itemAad(String uid, String id) =>
      utf8.encode('sara-vault-item:v1:$uid:$id');

  static String _b64(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List _decode(dynamic value, int minimum) {
    if (value is! String || value.isEmpty || value.length > 24000 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) {
      throw const FormatException('Un sobre cifrado de la bóveda no es válido.');
    }
    final bytes = Uint8List.fromList(base64Url.decode(base64Url.normalize(value)));
    if (bytes.length < minimum) {
      bytes.fillRange(0, bytes.length, 0);
      throw const FormatException('Un sobre cifrado de la bóveda está incompleto.');
    }
    return bytes;
  }
}
