import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/ai_agent_ultimate_service.dart';
import 'package:omnistudio_flutter_prototype/services/agent_credentials_service.dart';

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

  testWidgets('Sara creates a review-only API plan from a credential intent', (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'sara-api-planner-user'),
    );
    final credentialService = AgentCredentialService(
      authGateway: auth,
      client: MockClient((request) async {
        expect(request.url.path, '/v1/credentials');
        expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
        return http.Response(jsonEncode({
          'credentials': [{
            'id': 'cred-1',
            'label': 'Mi cuenta de prueba',
            'origin': 'https://api.example.com',
            'created_at': '2026-11-01T00:00:00.000Z',
          }],
        }), 200);
      }),
    );
    var aiWasCalled = false;
    final agent = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async {
        aiWasCalled = true;
        return http.Response(jsonEncode({'answer': 'unexpected'}), 200);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiChatScreen(
        authGateway: auth,
        agent: agent,
        credentialService: credentialService,
      )),
    ));
    await tester.enterText(find.byKey(const ValueKey('sara-prompt')), 'Sara, consulta mis datos');
    await tester.tap(find.byKey(const ValueKey('sara-send')));
    // The indeterminate send spinner remains behind the modal while the plan is reviewed.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Preparar plan de API para Sara'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('sara-api-url')),
      'https://api.example.com/v1/me',
    );
    await tester.tap(find.byKey(const ValueKey('sara-api-create-plan')));
    // Do not use pumpAndSettle: the indeterminate send spinner continues behind the dialog.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.textContaining('Plan de API preparado para revisión'), findsOneWidget);
    expect(find.textContaining('No ejecuté la solicitud'), findsOneWidget);
    expect(aiWasCalled, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    agent.close();
    await auth.dispose();
  });

  testWidgets('Sara never sends password-login intent to the AI model', (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'sara-password-intent-user'),
    );
    var aiWasCalled = false;
    final agent = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async {
        aiWasCalled = true;
        return http.Response(jsonEncode({'answer': 'unexpected'}), 200);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiChatScreen(authGateway: auth, agent: agent)),
    ));
    await tester.enterText(
      find.byKey(const ValueKey('sara-prompt')),
      'Entra con mi contraseña',
    );
    await tester.tap(find.byKey(const ValueKey('sara-send')));
    await tester.pumpAndSettle();

    expect(aiWasCalled, isFalse);
    expect(
      find.textContaining('La automatización segura de inicio de sesión web todavía no está disponible'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    agent.close();
    await auth.dispose();
  });
}
