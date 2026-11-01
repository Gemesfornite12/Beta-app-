import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/ai_agent_ultimate_service.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('uses production endpoint, sends only opted-in supported fields, and parses response', () async {
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((request) async {
        expect(request.url.toString(), AiAgentUltimateService.endpoint);
        expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
        expect(jsonDecode(request.body), {'prompt': 'Hola'});
        return http.Response(jsonEncode({
          'answer': 'Hola',
          'conversation_id': 'conv-1',
          'web_search': 'searched',
          'web_sources': [
            {'title': 'Source', 'url': 'https://example.com/page'},
            {'url': 'javascript:alert(1)'},
            {'url': 'file:///etc/passwd'},
          ],
        }), 200);
      }),
    );
    final response = await service.sendMessage(' Hola ');
    expect(response, isA<AiAgentChatResponse>());
    expect(response.answer, 'Hola');
    expect(response.conversationId, 'conv-1');
    expect(response.webSearchStatus, 'searched');
    expect(response.webSources, hasLength(1));
    expect(response.webSources.single.url, 'https://example.com/page');
    expect((await SharedPreferences.getInstance()).getString('ai_agent_ultimate_conversation_uid-1'), 'conv-1');
    service.close();
    await auth.dispose();
  });

  test('conversation identifier is UID-scoped and reused only for same UID', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_agent_ultimate_conversation_uid-1', 'saved-1');
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final bodies = <Map<String, dynamic>>[];
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'answer': 'OK', 'conversation_id': 'new-id'}), 200);
      }),
    );
    await service.sendMessage('first');
    expect(bodies.first['conversation_id'], 'saved-1');
    await service.startNewConversation();
    await service.sendMessage('second');
    expect(bodies.last.containsKey('conversation_id'), isFalse);
    service.close();
    await auth.dispose();
  });

  test('web search is omitted unless opted in, then sends supported field', () async {
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final bodies = <Map<String, dynamic>>[];
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'answer': 'OK'}), 200);
      }),
    );
    await service.sendMessage('one');
    expect(bodies.single.containsKey('web_search'), isFalse);
    await service.setWebSearchEnabled(true);
    await service.sendMessage('two');
    expect(bodies.last['web_search'], isTrue);
    service.close();
    await auth.dispose();
  });

  test('requires an authenticated Firebase session', () async {
    final auth = FakeAuthGateway();
    var requestSeen = false;
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async {
        requestSeen = true;
        return http.Response('{}', 200);
      }),
    );
    await expectLater(service.sendMessage('Hola'), throwsA(isA<StateError>()));
    expect(requestSeen, isFalse);
    service.close();
    await auth.dispose();
  });
}
