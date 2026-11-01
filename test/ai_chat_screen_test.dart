import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/ai_agent_ultimate_service.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('send renders structured response sources and controls are available',
      (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'sara-widget-test-user'),
    );
    var requestSeen = false;
    final agent = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((request) async {
        requestSeen = true;
        expect(request.url.toString(), AiAgentUltimateService.endpoint);
        expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
        expect(jsonDecode(request.body), {'prompt': 'Prueba Sara desde el botón'});
        return http.Response(jsonEncode({
          'answer': 'Respuesta del agente de prueba',
          'conversation_id': 'conv-widget',
          'web_sources': [
            {'title': 'Fuente segura', 'url': 'https://example.com'},
            {'title': 'No segura', 'url': 'javascript:alert(1)'},
          ],
        }), 200);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiChatScreen(authGateway: auth, agent: agent)),
    ));
    expect(find.byKey(const ValueKey('sara-new-conversation')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-web-search')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('sara-prompt')),
      'Prueba Sara desde el botón',
    );
    await tester.tap(find.byKey(const ValueKey('sara-send')));
    await tester.pumpAndSettle();

    expect(requestSeen, isTrue);
    expect(find.text('Respuesta del agente de prueba'), findsOneWidget);
    expect(find.text('Fuente segura\nhttps://example.com'), findsOneWidget);
    expect(find.text('No segura\njavascript:alert(1)'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    agent.close();
    await auth.dispose();
  });
}
