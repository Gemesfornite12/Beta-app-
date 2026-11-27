import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_chat_screen.dart';

void main() {
  testWidgets('Sara chat exposes image and video attachment controls', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'staging-test-user',
          baseUri: Uri.parse(
            'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
          ),
          client: MockClient((_) async => throw StateError('No request expected')),
          tokenProvider: () async => 'test-firebase-token',
        ),
      ),
    ));

    expect(find.byKey(const ValueKey('sara-chat-attach-image')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-chat-attach-video')), findsOneWidget);
    expect(find.byTooltip('Adjuntar imagen para analizar'), findsOneWidget);
    expect(find.byTooltip('Adjuntar vídeo para analizar'), findsOneWidget);
  });
}
