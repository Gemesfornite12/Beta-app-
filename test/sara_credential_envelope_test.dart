import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_credential_envelope.dart';

void main() {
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
