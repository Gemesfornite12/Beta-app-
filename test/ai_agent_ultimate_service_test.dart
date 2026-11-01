import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/ai_agent_ultimate_service.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  test('sends prompt to preview Worker with the signed-in Firebase ID token', () async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'ultimate-test-user'),
    );
    var requestSeen = false;
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((request) async {
        requestSeen = true;
        expect(request.method, 'POST');
        expect(request.url.toString(), 'https://ai-agent-ultimate-preview.gonzalez24029.workers.dev/v1/chat');
        expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
        expect(jsonDecode(request.body), {
          'prompt': 'Responde exactamente: AI Agent Ultimate conectado correctamente.',
        });
        return http.Response(
          jsonEncode({'answer': 'AI Agent Ultimate conectado correctamente.'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final answer = await service.sendMessage(
      'Responde exactamente: AI Agent Ultimate conectado correctamente.',
    );

    expect(requestSeen, isTrue);
    expect(answer, 'AI Agent Ultimate conectado correctamente.');
    service.close();
    await auth.dispose();
  });

  test('does not send if there is no authenticated Firebase session', () async {
    final auth = FakeAuthGateway();
    var requestSeen = false;
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async {
        requestSeen = true;
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      service.sendMessage('Hola'),
      throwsA(isA<Exception>()),
    );
    expect(requestSeen, isFalse);
    service.close();
    await auth.dispose();
  });
}
