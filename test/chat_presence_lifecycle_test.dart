import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_screen.dart';
import 'support/fake_content_repositories.dart';

void main() {
  testWidgets('Chat refreshes presence only while foreground and clears typing on pause',
      (tester) async {
    final repository = FakeChatRepository(
      channels: const [ChatChannel(id: 'channel-1', name: 'Equipo')],
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChatScreen(
          uid: 'test-user',
          email: 'test@example.test',
          repository: repository,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat-channel-channel-1')));
    await tester.pumpAndSettle();

    expect(repository.presenceUpdates, hasLength(1));
    await tester.pump(const Duration(seconds: 60));
    expect(repository.presenceUpdates, hasLength(2));

    await tester.enterText(find.byKey(const ValueKey('chat-message-input')), 'Hola');
    await tester.pump();
    expect(repository.typingWrites.last.isTyping, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(repository.typingWrites.last.isTyping, isFalse);

    await tester.pump(const Duration(seconds: 120));
    expect(repository.presenceUpdates, hasLength(2));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(repository.presenceUpdates, hasLength(3));

    await tester.pumpWidget(const SizedBox.shrink());
    await repository.dispose();
  });
}
