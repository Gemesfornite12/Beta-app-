import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  testWidgets('Sara is default and Ultimate remains unavailable', (tester) async {
    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'selector-test-user'),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiChatScreen(authGateway: auth)),
    ));
    await tester.pump();

    final sara = tester.widget<ChoiceChip>(find.byKey(const ValueKey('ai-mode-sara')));
    final ultimate = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('ai-mode-ultimate')),
    );
    expect(sara.selected, isTrue);
    expect(sara.onSelected, isNull);
    expect(ultimate.selected, isFalse);
    expect(ultimate.onSelected, isNull);
    expect(find.text('Ultimate · experimental'), findsOneWidget);
    expect(find.textContaining('El backend controla las consultas permitidas'), findsOneWidget);
    expect(find.textContaining('no hay herramientas de escritura'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.dispose();
  });
}
