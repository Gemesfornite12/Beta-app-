import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_screen.dart';
import 'support/fake_content_repositories.dart';

void main() {
  testWidgets('group chat loads recent messages first and older page on request',
      (tester) async {
    final messages = List<ChatMessage>.generate(
      72,
      (index) => ChatMessage(
        id: 'message-$index',
        channelId: 'group-1',
        senderName: 'Tester',
        senderEmail: 'tester@example.test',
        text: 'Mensaje $index',
        timestamp: index + 1,
      ),
    );
    final repository = FakeChatRepository(
      channels: const [
        ChatChannel(id: 'group-1', name: 'Grupo de prueba', isGroup: true),
      ],
      messages: messages,
    );
    addTearDown(repository.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatScreen(
          uid: 'test-uid',
          email: 'tester@example.test',
          repository: repository,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-channel-group-1')));
    await tester.pumpAndSettle();

    expect(find.text('Mensaje 71'), findsOneWidget);
    expect(find.text('Mensaje 21'), findsNothing);

    final messageList = find.byKey(const ValueKey('chat-message-list'));
    for (var attempt = 0;
        attempt < 40 && repository.olderPageRequests.isEmpty;
        attempt += 1) {
      await tester.drag(messageList, const Offset(0, 200));
      await tester.pumpAndSettle();
    }

    expect(repository.olderPageRequests, hasLength(1));
    expect(repository.olderPageRequests.single.beforeMessageId, 'message-22');
    final messageScrollable = find.descendant(
      of: messageList,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Mensaje 0'),
      -200,
      scrollable: messageScrollable,
    );
    await tester.pumpAndSettle();

    expect(find.text('Mensaje 0'), findsOneWidget);
    expect(find.byKey(const ValueKey('load-older-chat-messages')), findsNothing);
  });
}
