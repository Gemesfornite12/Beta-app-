import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/services/sara_conversation_repository.dart';

import 'support/fake_auth_gateway.dart';


class _FakeSaraHistory implements SaraConversationStore {
  int _nextId = 0;
  final Map<String, List<Map<String, dynamic>>> _messages = {};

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
  Future<void> renameConversation(String conversationId, String title) async {}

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
    _messages.remove(conversationId);
  }
}

void main() {
  testWidgets('AI Agent Ultimate is shown as the connected mode', (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'selector-test-user'),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiChatScreen(authGateway: auth, historyStore: _FakeSaraHistory())),
    ));
    await tester.pump();

    final ultimate = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('ai-mode-ultimate')),
    );
    expect(ultimate.selected, isTrue);
    expect(ultimate.onSelected, isNull);
    expect(find.text('AI Agent Ultimate'), findsOneWidget);
    expect(find.text('Ultimate · experimental'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.dispose();
  });
}
