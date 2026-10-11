import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_repository.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_screen.dart';

void main() {
  group('HttpSaraAssistantClient', () {
    test('returns the Rasa text without calling Felo when no fallback is marked',
        () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        expect(request.headers['authorization'], 'Bearer test-token');
        expect(jsonDecode(request.body), {'message': 'Hola'});
        return http.Response(jsonEncode([{'text': '¡Hola!'}]), 200);
      });
      final assistant = HttpSaraAssistantClient(
        client: client,
        baseUri: Uri.parse('https://example.test/'),
      );

      expect(
        await assistant.reply(idToken: 'test-token', userText: 'Hola'),
        '¡Hola!',
      );
      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/webhooks/rest/webhook');
    });

    test('uses the authenticated Felo fallback when Rasa marks it', () async {
      final requestedPaths = <String>[];
      final client = MockClient((request) async {
        requestedPaths.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer test-token');
        if (request.url.path == '/webhooks/rest/webhook') {
          return http.Response(
            jsonEncode([
              {
                'text': 'Respuesta de respaldo',
                'custom': {'sara_fallback': true},
              }
            ]),
            200,
          );
        }
        expect(request.url.path, '/api/felo/llm');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['protocol'], 'chat/completions');
        expect((body['messages'] as List).last['content'], '¿Qué tal?');
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'Muy bien, gracias.'}}
            ]
          }),
          200,
        );
      });
      final assistant = HttpSaraAssistantClient(
        client: client,
        baseUri: Uri.parse('https://example.test/'),
      );

      expect(
        await assistant.reply(idToken: 'test-token', userText: '¿Qué tal?'),
        'Muy bien, gracias.',
      );
      expect(requestedPaths, ['/webhooks/rest/webhook', '/api/felo/llm']);
    });
  });

  group('SaraRepository', () {
    test('stores each user message and the assistant reply under the same uid',
        () async {
      final history = _FakeHistoryStore();
      final assistant = _FakeAssistantClient('Respuesta de Sara');
      final repository = SaraRepository(
        identityProvider: _FakeIdentityProvider('uid-1'),
        historyStore: history,
        assistantClient: assistant,
      );

      await repository.sendMessage('uid-1', '  Hola Sara  ');

      expect(assistant.receivedText, 'Hola Sara');
      expect(history.messages.map((message) => message.role), ['user', 'assistant']);
      expect(history.messages.map((message) => message.text), ['Hola Sara', 'Respuesta de Sara']);
      expect(history.messages.every((message) => message.uid == 'uid-1'), isTrue);
    });

    test('does not write history when the signed-in uid does not match', () async {
      final history = _FakeHistoryStore();
      final repository = SaraRepository(
        identityProvider: _FakeIdentityProvider('uid-other'),
        historyStore: history,
        assistantClient: _FakeAssistantClient('No debería llamarse'),
      );

      await expectLater(
        repository.sendMessage('uid-1', 'Hola'),
        throwsA(isA<SaraAuthenticationException>()),
      );
      expect(history.messages, isEmpty);
    });
  });

  testWidgets('Sara screen sends text through its repository', (tester) async {
    final repository = _FakeConversationRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SaraScreen(uid: 'uid-1', repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Conversa con Sara'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('sara-message-input')), 'Hola');
    await tester.tap(find.byKey(const ValueKey('sara-send-button')));
    await tester.pumpAndSettle();

    expect(repository.sentMessages, ['Hola']);
  });
}

class _FakeIdentityProvider implements SaraIdentityProvider {
  _FakeIdentityProvider(this.currentUid);

  @override
  final String? currentUid;

  @override
  Future<String?> idTokenFor(String uid) async =>
      uid == currentUid ? 'test-token' : null;
}

class _FakeHistoryStore implements SaraHistoryStore {
  final List<SaraMessage> messages = [];
  int _nextId = 0;

  @override
  Stream<List<SaraMessage>> watchHistory(String uid) =>
      Stream.value(messages.where((message) => message.uid == uid).toList());

  @override
  Future<void> append({
    required String uid,
    required String role,
    required String text,
  }) async {
    messages.add(SaraMessage(
      id: 'test-${_nextId++}',
      uid: uid,
      role: role,
      text: text,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }
}

class _FakeConversationRepository implements SaraConversationRepository {
  final List<String> sentMessages = [];

  @override
  Stream<List<SaraMessage>> watchHistory(String uid) =>
      Stream.value(const <SaraMessage>[]);

  @override
  Future<void> sendMessage(String uid, String text) async {
    sentMessages.add(text);
  }
}

class _FakeAssistantClient implements SaraAssistantClient {
  _FakeAssistantClient(this.response);

  final String response;
  String? receivedText;

  @override
  Future<String> reply({required String idToken, required String userText}) async {
    receivedText = userText;
    return response;
  }
}
