import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/sara_task_service.dart';
import 'support/fake_auth_gateway.dart';

const id = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  late FakeAuthGateway auth;
  setUp(() => auth = FakeAuthGateway(
    initialUser: const AuthIdentity(uid: 'sara-task-test-user'),
  ));
  tearDown(() => auth.dispose());

  test('creates a task using the Firebase ID token', () async {
    final service = SaraTaskService(
      authGateway: auth,
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/tasks');
        expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
        expect(jsonDecode(request.body), {'prompt': 'Investiga este tema'});
        return http.Response(jsonEncode({
          'task_id': id, 'status': 'queued', 'workflow_id': 'workflow-1',
        }), 202);
      }),
    );
    final task = await service.createTask(' Investiga este tema ');
    expect(task.id, id);
    expect(task.status, 'queued');
    expect(task.workflowId, 'workflow-1');
    service.close();
  });

  test('parses tasks that require approval', () async {
    final service = SaraTaskService(
      authGateway: auth,
      client: MockClient((_) async => http.Response(jsonEncode({
        'task_id': id, 'approval_id': 'approval-1',
        'status': 'waiting_approval',
      }), 202)),
    );
    final task = await service.createTask('Solicita una acción');
    expect(task.needsApproval, isTrue);
    expect(task.approvalId, 'approval-1');
    service.close();
  });

  test('loads task status and its saved steps', () async {
    final service = SaraTaskService(
      authGateway: auth,
      client: MockClient((request) async {
        if (request.url.path == '/v1/tasks/$id') {
          return http.Response(jsonEncode({
            'id': id, 'status': 'running',
            'created_at': '2026-11-02T12:00:00Z',
          }), 200);
        }
        return http.Response(jsonEncode({'task_id': id, 'steps': [{
          'id': 'step-1', 'step_number': 1, 'agent_name': 'research',
          'status': 'completed', 'output': 'Hallazgos iniciales',
        }]}), 200);
      }),
    );
    expect((await service.getTask(id)).status, 'running');
    final steps = await service.getSteps(id);
    expect(steps.single.agentName, 'research');
    expect(steps.single.output, 'Hallazgos iniciales');
    service.close();
  });

  test('sends an explicit approval decision', () async {
    final service = SaraTaskService(
      authGateway: auth,
      client: MockClient((request) async {
        expect(jsonDecode(request.body), {'decision': 'approve'});
        return http.Response(jsonEncode({
          'task_id': id, 'status': 'queued', 'workflow_id': 'workflow-2',
        }), 202);
      }),
    );
    final task = await service.decide(id, approve: true);
    expect(task.status, 'queued');
    service.close();
  });

  test('rejects empty prompts without a request', () async {
    final service = SaraTaskService(
      authGateway: auth,
      client: MockClient((_) async => throw StateError('unexpected request')),
    );
    await expectLater(service.createTask(' '), throwsArgumentError);
    service.close();
  });

  test('requires an authenticated Firebase user', () async {
    await auth.signOut();
    final service = SaraTaskService(
      authGateway: auth,
      client: MockClient((_) async => throw StateError('unexpected request')),
    );
    await expectLater(service.createTask('Consulta'), throwsStateError);
    service.close();
  });
}
