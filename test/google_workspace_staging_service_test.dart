import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/google_workspace_staging_service.dart';

void main() {
  test('calculates the exact SHA-256 required for Drive upload approval', () {
    final service = GoogleWorkspaceStagingService();
    expect(
      service.sha256Hex(Uint8List.fromList('abc'.codeUnits)),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    service.close();
  });

  test('keeps the action preview and expiry attached to the approval', () {
    final approval = GoogleWorkspaceApproval(
      id: '123e4567-e89b-12d3-a456-426614174000',
      action: 'gmail.send',
      preview: const {'to': 'test@example.com', 'subject': 'Test'},
      expiresAt: DateTime.utc(2026, 11, 9),
    );

    expect(approval.id, startsWith('123e4567'));
    expect(approval.action, 'gmail.send');
    expect(approval.preview['to'], 'test@example.com');
    expect(approval.expiresAt, DateTime.utc(2026, 11, 9));
  });
}
