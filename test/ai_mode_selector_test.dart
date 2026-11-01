import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  testWidgets('AI Agent Ultimate is shown as the connected mode', (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'selector-test-user'),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiChatScreen(authGateway: auth)),
    ));
    await tester.pump();

    final ultimate = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('ai-mode-ultimate')),
    );
    expect(ultimate.selected, isTrue);
    expect(ultimate.onSelected, isNull);
    expect(find.text('AI Agent Ultimate'), findsOneWidget);
    expect(find.text('Ultimate · experimental'), findsNothing);
    expect(find.byKey(const ValueKey('ai-agent-ultimate-smoke-test')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.dispose();
  });
}
