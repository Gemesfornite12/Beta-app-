import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/ai_agent_ultimate_service.dart';
import 'package:omnistudio_flutter_prototype/services/sara_conversation_repository.dart';
import 'package:omnistudio_flutter_prototype/services/sara_task_service.dart';

import 'support/fake_auth_gateway.dart';


class _FakeSaraHistory implements SaraConversationStore {
  int _nextId = 0;
  final Map<String, List<Map<String, dynamic>>> _messages = {};
  final Map<String, String> titles = {};
  final Set<String> deletedConversationIds = {};

  @override
  Stream<List<SaraConversation>> watchConversations() => Stream.value([
        SaraConversation(
          id: 'test-conversation',
          title: 'Prueba',
          updatedAt: DateTime.utc(2026),
          preview: '',
        ),
      ]);

  @override
  Stream<List<Map<String, dynamic>>> watchMessages(String conversationId) =>
      Stream.value(_messages[conversationId] ?? const []);

  @override
  Future<String> createConversation({String title = 'Nueva conversación'}) async {
    _nextId++;
    final id = 'test-conversation-$_nextId';
    _messages[id] = [];
    return id;
  }

  @override
  Future<String?> getWorkerConversationId(String conversationId) async => null;

  @override
  Future<void> setWorkerConversationId(String conversationId, String workerId) async {}

  @override
  Future<void> renameConversation(String conversationId, String title) async {
    titles[conversationId] = title;
  }

  @override
  Future<void> addMessage({
    required String conversationId,
    required String role,
    required String text,
    List<Map<String, dynamic>> sources = const [],
  }) async {
    _messages.putIfAbsent(conversationId, () => []).add({
      'id': 'message-${_messages[conversationId]!.length}',
      'role': role,
      'text': text,
      'sources': sources,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    deletedConversationIds.add(conversationId);
    _messages.remove(conversationId);
  }



}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('conversation history can rename a conversation', (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'sara-rename-test-user'),
    );
    final history = _FakeSaraHistory();
    final agent = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async => http.Response(
            jsonEncode({'answer': 'Respuesta de prueba'}),
            200,
          )),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AiChatScreen(
          authGateway: auth,
          agent: agent,
          historyStore: history,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sara-history')));
    await tester.pumpAndSettle();
    expect(find.text('Historial de Sara'), findsOneWidget);
    await tester.tap(find.byTooltip('Renombrar conversación'));
    await tester.pumpAndSettle();

    final field = find.widgetWithText(TextField, 'Nombre de la conversación');
    await tester.enterText(field, 'Mi conversación editada');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();

    expect(history.titles['test-conversation'], 'Mi conversación editada');

    await tester.pumpWidget(const SizedBox.shrink());
    agent.close();
    await auth.dispose();
  });

  testWidgets('conversation history asks before deleting a conversation',
      (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'sara-delete-test-user'),
    );
    final history = _FakeSaraHistory();
    final agent = AiAgentUltimateService(
      authGateway: auth,
      client: MockClient((_) async => http.Response(
            jsonEncode({'answer': 'Respuesta de prueba'}),
            200,
          )),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AiChatScreen(
          authGateway: auth,
          agent: agent,
          historyStore: history,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sara-history')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Eliminar conversación'));
    await tester.pumpAndSettle();

    expect(find.text('¿Quieres eliminar "Prueba" y todos sus mensajes? Esta acción no se puede deshacer.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
    await tester.pumpAndSettle();

    expect(history.deletedConversationIds, contains('test-conversation'));

    await tester.pumpWidget(const SizedBox.shrink());
    agent.close();
    await auth.dispose();
  });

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
      home: Scaffold(body: AiChatScreen(authGateway: auth, agent: agent, historyStore: _FakeSaraHistory())),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sara-new-conversation')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-web-search')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('sara-prompt')),
      'Prueba Sara desde el botón',
    );
    await tester.tap(find.byKey(const ValueKey('sara-send')));
    await tester.pumpAndSettle();

    expect(requestSeen, isTrue);
    expect(
      (tester.widget<AiChatScreen>(find.byType(AiChatScreen)).historyStore as _FakeSaraHistory)
          .titles.values,
      contains('Prueba Sara desde el botón'),
    );
    expect(find.text('Respuesta del agente de prueba'), findsOneWidget);
    expect(find.text('Fuente segura\nhttps://example.com'), findsOneWidget);
    expect(find.text('No segura\njavascript:alert(1)'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    agent.close();
    await auth.dispose();
  });
  testWidgets('Sara can create an authenticated task from the chat screen',
      (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'sara-task-widget-user'),
    );
    final history = _FakeSaraHistory();
    var createRequestSeen = false;
    final tasks = SaraTaskService(
      authGateway: auth,
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer mock-firebase-id-token');
        if (request.method == 'POST' && request.url.path == '/v1/tasks') {
          createRequestSeen = true;
          expect(jsonDecode(request.body), {'prompt': 'Investiga opciones de aprendizaje'});
          return http.Response(jsonEncode({
            'task_id': '123e4567-e89b-42d3-a456-426614174000',
            'status': 'queued',
          }), 202);
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AiChatScreen(
          authGateway: auth,
          agent: AiAgentUltimateService(
            authGateway: auth,
            client: MockClient((_) async => http.Response('{}', 200)),
          ),
          historyStore: history,
          taskService: tasks,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sara-create-task')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Investiga opciones de aprendizaje');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear tarea'));
    await tester.pumpAndSettle();

    expect(createRequestSeen, isTrue);
    expect(find.text('Tarea de Sara'), findsOneWidget);
    expect(find.text('Estado: queued'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    tasks.close();
    await auth.dispose();
  });

}
