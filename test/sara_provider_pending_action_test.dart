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
  test('recognizes GitHub file and pull request writes', () {
    final file = SaraProviderPendingAction.fromJson({
      'provider': 'github',
      'action': 'write_file',
      'details': {
        'owner': 'Omnistudio-oficial',
        'repo': 'demo',
        'path': 'README.md',
        'branch': 'docs-update',
        'content': 'hello',
      },
      'approval_id': '123e4567-e89b-12d3-a456-426614174000',
      'idempotency_key': '123e4567-e89b-12d3-a456-426614174001',
      'expires_at': '2026-11-09T02:00:00.000Z',
    });
    expect(file.isSupported, isTrue);
    expect(file.toExecuteJson()['provider'], 'github');
  });

  test('recognizes custom API connector writes and blocks reads', () {
    final write = SaraProviderPendingAction.fromJson({
      'provider': 'custom_api',
      'action': 'api_request',
      'details': {
        'connector_id': '123e4567-e89b-12d3-a456-426614174000',
        'method': 'PATCH',
        'path': '/items/1',
        'body': {'active': true},
      },
      'approval_id': '123e4567-e89b-12d3-a456-426614174000',
      'idempotency_key': '123e4567-e89b-12d3-a456-426614174001',
      'expires_at': '2026-11-09T02:00:00.000Z',
    });
    final read = SaraProviderPendingAction.fromJson({
      'provider': 'custom_api',
      'action': 'api_request',
      'details': {'connector_id': '123e4567-e89b-12d3-a456-426614174000', 'method': 'GET'},
      'approval_id': '123e4567-e89b-12d3-a456-426614174000',
      'idempotency_key': '123e4567-e89b-12d3-a456-426614174001',
      'expires_at': '2026-11-09T02:00:00.000Z',
    });
    expect(write.isSupported, isTrue);
    expect(read.isSupported, isFalse);
  });

  test('recognizes Slack thread and moderation actions', () {
    for (final actionName in [
      'thread_reply',
      'reaction_add',
      'reaction_remove',
      'pin_message',
      'unpin_message',
    ]) {
      final action = SaraProviderPendingAction.fromJson({
        'provider': 'slack',
        'action': actionName,
        'details': {'channel': 'C12345678', 'text': 'Hello'},
        'approval_id': '123e4567-e89b-12d3-a456-426614174000',
        'idempotency_key': '123e4567-e89b-12d3-a456-426614174001',
        'expires_at': '2026-11-09T02:00:00.000Z',
      });
      expect(action.isSupported, isTrue, reason: actionName);
    }
  });

  test('recognizes every supported GitHub extended and automation write', () {
    for (final actionName in [
      'comment_issue',
      'update_issue',
      'update_pull_request',
      'merge_pull_request',
      'create_release',
      'workflow_dispatch',
      'create_review',
    ]) {
      final action = SaraProviderPendingAction.fromJson({
        'provider': 'github',
        'action': actionName,
        'details': {'owner': 'owner', 'repo': 'repo'},
        'approval_id': '123e4567-e89b-12d3-a456-426614174000',
        'idempotency_key': '123e4567-e89b-12d3-a456-426614174001',
        'expires_at': '2026-11-09T02:00:00.000Z',
      });
      expect(action.isSupported, isTrue, reason: actionName);
    }
  });

}
