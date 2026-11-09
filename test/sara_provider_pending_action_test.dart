import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_provider_pending_action.dart';

void main() {
  test('parses a private GitHub repository approval for explicit confirmation', () {
    final action = SaraProviderPendingAction.fromJson({
      'provider': 'github',
      'action': 'create_repository',
      'details': {
        'action': 'create_repository',
        'name': 'prueba',
        'private': true,
        'auto_init': true,
      },
      'approval_id': '123e4567-e89b-12d3-a456-426614174000',
      'idempotency_key': '123e4567-e89b-12d3-a456-426614174001',
      'expires_at': '2026-11-09T02:00:00.000Z',
    });

    expect(action.isSupported, isTrue);
    expect(action.provider, 'github');
    expect(action.action, 'create_repository');
    expect(action.details['name'], 'prueba');
    expect(action.details['private'], isTrue);
    expect(action.toExecuteJson()['approval_id'], action.approvalId);
    expect(action.toExecuteJson()['idempotency_key'], action.idempotencyKey);
  });

  test('parses a Slack send-message approval without executing it', () {
    final action = SaraProviderPendingAction.fromJson({
      'provider': 'slack',
      'action': 'send_message',
      'details': {'channel': 'C12345678', 'text': 'Hola equipo'},
      'approval_id': '123e4567-e89b-12d3-a456-426614174000',
      'idempotency_key': '123e4567-e89b-12d3-a456-426614174001',
      'expires_at': '2026-11-09T02:00:00.000Z',
    });

    expect(action.isSupported, isTrue);
    expect(action.details['channel'], 'C12345678');
    expect(action.details['text'], 'Hola equipo');
    expect(action.toExecuteJson()['provider'], 'slack');
  });

  test('rejects unsupported providers and action types', () {
    final action = SaraProviderPendingAction.fromJson({
      'provider': 'github',
      'action': 'delete_repository',
      'details': {'name': 'prueba'},
      'approval_id': 'approval',
      'idempotency_key': 'key',
      'expires_at': '',
    });

    expect(action.isSupported, isFalse);
  });
}
