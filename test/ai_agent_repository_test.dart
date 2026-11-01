import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_agent_repository.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  test('sends prompt with Firebase ID token and parses model answer', () async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'test-user'),
    );
    var requestSeen = false;
    final client = MockClient((request) async {
      requestSeen = true;
      expect(request.method, 'POST');
      expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
      expect(jsonDecode(request.body), {'prompt': 'Hola Sara'});
      return http.Response(
        jsonEncode({
          'answer': 'Hola. Soy Sara.',
          'execution': 'model_only',
          'provider': 'cloudflare-workers-ai',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = AiAgentRepository(authGateway: auth, client: client);

    final reply = await repository.sendMessage('  Hola Sara  ');

    expect(requestSeen, isTrue);
    expect(reply.answer, 'Hola. Soy Sara.');
    expect(reply.approvalRequired, isFalse);
    expect(reply.execution, 'model_only');
    expect(reply.provider, 'cloudflare-workers-ai');
    expect(reply.toolsExecuted, isEmpty);
    repository.close();
    await auth.dispose();
  });

  test('parses only server-reported read-only tool execution metadata', () async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'test-user'),
    );
    final repository = AiAgentRepository(
      authGateway: auth,
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'answer': 'Tu perfil indica que...',
              'execution': 'tool_executed',
              'tools_executed': [
                'firebase_get_my_profile',
                123,
                'firebase_list_my_posts',
              ],
              'tool_result': {'username': 'demo'},
            }),
            200,
          )),
    );

    final reply = await repository.sendMessage('Muestra mi perfil');

    expect(reply.execution, 'tool_executed');
    expect(reply.toolsExecuted, [
      'firebase_get_my_profile',
      'firebase_list_my_posts',
    ]);
    expect(reply.toolResult, {'username': 'demo'});
    repository.close();
    await auth.dispose();
  });

  test('does not send a request without an authenticated ID token', () async {
    final auth = FakeAuthGateway();
    var requestSeen = false;
    final repository = AiAgentRepository(
      authGateway: auth,
      client: MockClient((_) async {
        requestSeen = true;
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      repository.sendMessage('Hola'),
      throwsA(isA<AiAgentException>()),
    );
    expect(requestSeen, isFalse);
    repository.close();
    await auth.dispose();
  });

  test('surfaces approval-required response without pretending an action ran', () async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'test-user'),
    );
    final repository = AiAgentRepository(
      authGateway: auth,
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'status': 'approval_required',
              'reason': 'sensitive_action_detected',
              'execution': 'not_executed',
            }),
            202,
          )),
    );

    final reply = await repository.sendMessage('Realiza una acción sensible');

    expect(reply.approvalRequired, isTrue);
    expect(reply.execution, 'not_executed');
    expect(reply.toolsExecuted, isEmpty);
    expect(reply.answer, contains('autorización explícita'));
    repository.close();
    await auth.dispose();
  });
}
