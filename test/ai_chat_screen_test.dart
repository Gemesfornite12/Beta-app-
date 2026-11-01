import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/ai_agent_ultimate_service.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  testWidgets('normal send button forwards prompt to AI Agent Ultimate service',
      (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'sara-widget-test-user'),
    );
    var requestSeen = false;
    final agent = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((request) async {
        requestSeen = true;
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          AiAgentUltimateService.previewEndpoint,
        );
        expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
        expect(jsonDecode(request.body), {'prompt': 'Prueba Sara desde el botón'});
        return http.Response(
          jsonEncode({'answer': 'Respuesta del agente de prueba'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiChatScreen(authGateway: auth, agent: agent)),
    ));
    await tester.enterText(
      find.byKey(const ValueKey('sara-prompt')),
      '  Prueba Sara desde el botón  ',
    );
    await tester.tap(find.byKey(const ValueKey('sara-send')));
    await tester.pumpAndSettle();

    expect(requestSeen, isTrue);
    expect(find.text('Prueba Sara desde el botón'), findsOneWidget);
    expect(find.text('Respuesta del agente de prueba'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    agent.close();
    await auth.dispose();
  });
}
