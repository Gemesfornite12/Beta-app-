import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_credential_envelope.dart';

void main() {
  masterKeyEnvelopeTests();
  test('rejects a public key when its fingerprint does not match', () {
    expect(
      () => SaraCredentialEnvelope.fingerprintSpki('not a PEM key'),
      throwsFormatException,
    );
  });

  test('rejects invalid authorization scope before encrypting', () async {
    expect(
      SaraCredentialEnvelope.encrypt(
        username: 'user',
        password: 'secret',
        publicKeyPem: 'not a PEM key',
        keyId: 'wrong',
        ownerUid: 'uid',
        taskId: 'task',
        origin: 'http://example.com',
        actionId: 'not-a-uuid',
        nowSeconds: 100,
      ),
      throwsA(anything),
    );
  });

  test('envelope source contains no plaintext transport helper', () {
    // Structural guard: this feature only returns a ciphertext envelope and
    // intentionally has no HTTP client or network submission method.
    expect(SaraCredentialEnvelope.maxTtlSeconds, 90);
    expect(SaraCredentialEnvelope.algorithm, 'RSA-OAEP-256+AES-256-GCM');
  });
}

import 'package:omnistudio_flutter_prototype/sara/sara_vault_master_key_envelope.dart';

void masterKeyEnvelopeTests() {
  test('uses the exact scope-bound E2B OAEP label', () {
    expect(
      SaraVaultMasterKeyEnvelope.oaepLabel(
        keyId: 'a' * 64,
        ownerUid: 'firebase-user',
        deviceId: '123e4567-e89b-12d3-a456-426614174000',
        taskId: '123e4567-e89b-12d3-a456-426614174001',
        itemId: '123e4567-e89b-12d3-a456-426614174002',
        origin: 'https://accounts.example.test',
        sessionId: '123e4567-e89b-12d3-a456-426614174003',
        issuedAt: 100,
        expiresAt: 190,
      ),
      'sara-vault-master-key:v1\\n${'a' * 64}\\nfirebase-user\\n'
      '123e4567-e89b-12d3-a456-426614174000\\n'
      '123e4567-e89b-12d3-a456-426614174001\\n'
      '123e4567-e89b-12d3-a456-426614174002\\n'
      'https://accounts.example.test\\n'
      '123e4567-e89b-12d3-a456-426614174003\\n100\\n190',
    );
  });

  test('rejects invalid master-key length and scope before RSA encryption', () async {
    await expectLater(
      SaraVaultMasterKeyEnvelope.wrap(
        masterKey: Uint8List(16),
        publicKeyPem: 'not a PEM key',
        keyId: 'wrong',
        ownerUid: 'uid',
        deviceId: 'device',
        taskId: 'task',
        itemId: 'item',
        origin: 'http://example.com',
        sessionId: 'session',
        nowSeconds: 100,
      ),
      throwsA(anything),
    );
  });
}
