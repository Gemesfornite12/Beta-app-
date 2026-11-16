import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_chat_screen.dart';

void main() {
  testWidgets('ordinary API-capable action stays in chat and never opens navigation', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/chat') {
        return http.Response(jsonEncode({
          'answer': 'Puedo ayudarte con esta operación.',
          'conversation_id': 'chat-1',
          'execution': 'model_with_persistent_memory',
          'tools_executed': [],
        }), 200);
      }
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraChatScreen(
        uid: 'test-user',
        baseUri: Uri.parse(SaraChatScreen.apiBaseUrl),
        client: client,
        tokenProvider: () async => 'firebase-test-token',
      ),
    ));

    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')),
        'Crea un repositorio en GitLab');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(requests.where((r) => r.url.path == '/v1/chat'), hasLength(1));
    expect(requests.where((r) => r.url.path == '/v1/tasks'), isEmpty);
    expect(find.text('No ejecuté ninguna acción externa ni abrí el navegador. En este momento esta solicitud no tiene una herramienta API conectada y habilitada para ejecutarla. Puedo explicarte los pasos, o podemos integrar la API oficial correspondiente.'), findsOneWidget);
    expect(find.text('Tareas autÃ³nomas'), findsNothing);
  });

  testWidgets('explicit browser request opens the browser task screen', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/tasks' && request.method == 'POST') {
        return http.Response(jsonEncode({'task_id':'task-1','workflow_id':'workflow-1','status':'queued'}), 202);
      }
      if (request.url.path == '/v1/browser/providers') {
        return http.Response(jsonEncode({'providers': []}), 200);
      }
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraChatScreen(
        uid: 'test-user',
        baseUri: Uri.parse(SaraChatScreen.apiBaseUrl),
        client: client,
        tokenProvider: () async => 'firebase-test-token',
      ),
    ));

    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')),
        'Abre el navegador en https://example.com');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(find.text('Sara · Navegación web'), findsOneWidget);
    expect(requests.where((r) => r.url.path == '/v1/chat'), isEmpty);
  });
}
