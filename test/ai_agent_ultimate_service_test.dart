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

  test('automatically requests web search for explicit Internet research', () async {
    final auth = FakeAuthGateway(initialUser: const AuthIdentity(uid: 'uid-1'));
    final bodies = <Map<String, dynamic>>[];
    final service = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'answer': 'OK'}), 200);
      }),
    );
    await service.sendMessage('Hola Sara');
    expect(bodies.last.containsKey('web_search'), isFalse);
    await service.sendMessage(
      'Sara, busca en Internet las noticias tecnológicas más importantes de hoy',
    );
    expect(bodies.last['web_search'], isTrue);
    service.close();
    await auth.dispose();
  });

  test('recognizes explicit web-search intent in Spanish and English', () {
    expect(
      AiAgentUltimateService.shouldRequestWebSearch('Busca en Internet el precio actual del bitcoin'),
      isTrue,
    );
    expect(
      AiAgentUltimateService.shouldRequestWebSearch('Search the web for latest technology news'),
      isTrue,
    );
    expect(AiAgentUltimateService.shouldRequestWebSearch('Explícame qué es una API'), isFalse);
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
