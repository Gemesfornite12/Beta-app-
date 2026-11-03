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
          'provider': 'cloudflare-workers-ai',
          'web_sources': [
            {'title': 'Source', 'url': 'https://example.com/page', 'description': 'A useful source'},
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
    expect(response.webSearch, 'searched');
    expect(response.provider, 'cloudflare-workers-ai');
    expect(response.webSources, hasLength(1));
    expect(response.webSources.single.url, 'https://example.com/page');
    expect(response.webSources.single.title, 'Source');
    expect(response.webSources.single.description, 'A useful source');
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

  test('staging endpoint and local conversation key stay isolated from production', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_agent_ultimate_conversation_uid-1', 'production-conversation');
    await prefs.setString('ai_agent_sara_staging_conversation_uid-1', 'staging-conversation');
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final service = AiAgentUltimateService(
      authGateway: auth,
      endpoint: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/chat',
      conversationKeyPrefix: 'ai_agent_sara_staging_conversation_',
      client: MockClient((request) async {
        expect(
          request.url.host,
          'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
        );
        expect(
          (jsonDecode(request.body) as Map<String, dynamic>)['conversation_id'],
          'staging-conversation',
        );
        return http.Response(jsonEncode({
          'answer': 'Staging OK',
          'conversation_id': 'staging-next',
        }), 200);
      }),
    );

    await service.sendMessage('Prueba staging');
    expect(
      prefs.getString('ai_agent_sara_staging_conversation_uid-1'),
      'staging-next',
    );
    expect(
      prefs.getString('ai_agent_ultimate_conversation_uid-1'),
      'production-conversation',
    );

    await service.startNewConversation();
    expect(
      prefs.getString('ai_agent_sara_staging_conversation_uid-1'),
      isNull,
    );
    expect(
      prefs.getString('ai_agent_ultimate_conversation_uid-1'),
      'production-conversation',
    );
    service.close();
    await auth.dispose();
  });

  test('staging worker conversation IDs are isolated per Firebase chat', () async {
    final prefs = await SharedPreferences.getInstance();
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final bodies = <Map<String, dynamic>>[];
    var responseNumber = 0;
    final service = AiAgentUltimateService(
      authGateway: auth,
      endpoint: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/chat',
      conversationKeyPrefix: 'ai_agent_sara_staging_conversation_',
      client: MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        responseNumber++;
        return http.Response(jsonEncode({
          'answer': 'OK',
          'conversation_id': 'worker-conversation-$responseNumber',
        }), 200);
      }),
    );

    await service.sendMessage(
      'Primer mensaje',
      useStoredConversation: true,
      conversationStorageId: 'ai_test_chat_one',
    );
    await service.sendMessage(
      'Segundo mensaje',
      useStoredConversation: true,
      conversationStorageId: 'ai_test_chat_one',
    );
    await service.sendMessage(
      'Otra conversación',
      useStoredConversation: true,
      conversationStorageId: 'ai_test_chat_two',
    );

    expect(bodies[0].containsKey('conversation_id'), isFalse);
    expect(bodies[1]['conversation_id'], 'worker-conversation-1');
    expect(bodies[2].containsKey('conversation_id'), isFalse);
    expect(
      prefs.getString('ai_agent_sara_staging_conversation_uid-1_ai_test_chat_one'),
      'worker-conversation-2',
    );
    expect(
      prefs.getString('ai_agent_sara_staging_conversation_uid-1_ai_test_chat_two'),
      'worker-conversation-3',
    );
    expect(
      prefs.getString('ai_agent_sara_staging_conversation_uid-1'),
      isNull,
    );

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
  test('parses actual structured Worker errors without assuming optional diagnostics', () async {
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async => http.Response(
        jsonEncode({'error': 'workers_ai_request_failed'}), 500)),
    );
    await expectLater(service.sendMessage('hello'),
      throwsA(isA<AiAgentServiceException>()
        .having((e) => e.statusCode, 'statusCode', 500)
        .having((e) => e.message, 'message', 'Error HTTP 500: workers_ai_request_failed')
        .having((e) => e.errorCode, 'errorCode', 'workers_ai_request_failed')
        .having((e) => e.stage, 'stage', isNull)
        .having((e) => e.requestId, 'requestId', isNull)));
    service.close(); await auth.dispose();
  });

  test('uses cf-ray as safe request ID fallback', () async {
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async => http.Response(
        jsonEncode({'error': 'supabase_lookup_failed', 'stage': 'history_read'}),
        500, headers: {'cf-ray': 'ray-1234567890-ABC'})),
    );
    await expectLater(service.sendMessage('hello'),
      throwsA(isA<AiAgentServiceException>()
        .having((e) => e.errorCode, 'errorCode', 'supabase_lookup_failed')
        .having((e) => e.stage, 'stage', 'history_read')
        .having((e) => e.requestId, 'requestId', 'ray-1234567890-ABC')));
    service.close(); await auth.dispose();
  });

  test('malformed and non-map error bodies never leak raw content', () async {
    for (final body in ['provider-secret raw output', '["private provider data"]']) {
      final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
      final service = AiAgentUltimateService(authGateway: auth,
        client: MockClient((_) async => http.Response(body, 502)));
      await expectLater(service.sendMessage('hello'),
        throwsA(isA<AiAgentServiceException>()
          .having((e) => e.errorCode, 'errorCode', isNull)
          .having((e) => e.message, 'message', isNot(contains('provider-secret')))
          .having((e) => e.message, 'message', isNot(contains('private provider data')))));
      service.close(); await auth.dispose();
    }
  });


  test('missing web_search defaults to not_requested without claiming no search ran', () async {
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async => http.Response(
        jsonEncode({'answer': 'OK'}), 200)),
    );
    final response = await service.sendMessage('hello');
    expect(response.webSearch, 'not_requested');
    expect(response.webSearchStatus, 'not_requested');
    service.close();
    await auth.dispose();
  });

  test('preserves Worker web-search status values without inferring execution', () async {
    for (final status in ['searched', 'empty', 'not_requested']) {
      final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
      final service = AiAgentUltimateService(authGateway: auth,
        client: MockClient((_) async => http.Response(
          jsonEncode({'answer': 'OK', 'web_search': status}), 200)));
      final response = await service.sendMessage('hello');
      expect(response.webSearch, status);
      expect(response.webSearchStatus, status);
      service.close(); await auth.dispose();
    }
  });

}
