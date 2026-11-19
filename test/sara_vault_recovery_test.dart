import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_vault_recovery.dart';

void main() {
  group('SaraVaultRecovery', () {
    test('creates an opaque envelope and restores the same master key', () async {
      final created = await SaraVaultRecovery.create(ownerUid: 'firebase-user-1');
      expect(created.recoveryPhrase, isNotEmpty);
      expect(created.masterKey, hasLength(32));
      expect(created.envelope.keys, containsAll([
        'version', 'kdf', 'iterations', 'salt', 'iv', 'ciphertext',
      ]));
      expect(created.envelope['ciphertext'], isNot(contains('firebase-user-1')));

      final restored = await SaraVaultRecovery.restore(
        ownerUid: 'firebase-user-1',
        recoveryPhrase: created.recoveryPhrase,
        envelope: created.envelope,
      );
      expect(restored, orderedEquals(created.masterKey));
      created.masterKey.fillRange(0, created.masterKey.length, 0);
      restored.fillRange(0, restored.length, 0);
    });

    test('rejects a wrong recovery phrase', () async {
      final created = await SaraVaultRecovery.create(ownerUid: 'firebase-user-2');
      await expectLater(
        SaraVaultRecovery.restore(
          ownerUid: 'firebase-user-2',
          recoveryPhrase: 'wrong-recovery-phrase',
          envelope: created.envelope,
        ),
        throwsA(anything),
      );
      created.masterKey.fillRange(0, created.masterKey.length, 0);
    });

    test('binds the recovery envelope to the Firebase owner UID', () async {
      final created = await SaraVaultRecovery.create(ownerUid: 'owner-a');
      await expectLater(
        SaraVaultRecovery.restore(
          ownerUid: 'owner-b',
          recoveryPhrase: created.recoveryPhrase,
          envelope: created.envelope,
        ),
        throwsA(anything),
      );
      created.masterKey.fillRange(0, created.masterKey.length, 0);
    });
  });
}
