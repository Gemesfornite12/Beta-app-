import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_chat_screen.dart';

void main() {
  testWidgets('login requests with an explicit HTTPS URL start the supervised E2B session from chat',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], 'Inicia sesión en https://example.com');
        return http.Response(jsonEncode({
          'answer': 'El navegador supervisado está listo.',
          'conversation_id': 'conversation-test',
          'provider': 'e2b',
          'browser': 'chromium',
          'session_id': '00000000-0000-4000-8000-000000000001',
          'e2b_verified': true,
        }), 200);
      }
      if (request.url.path == '/v1/browser/e2b/session/human-ticket') {
        return http.Response(jsonEncode({
          'human_control_url':
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/browser/e2b/human-control#ticket=test-ticket',
        }), 201);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Inicia sesión en https://example.com',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, [
      '/v1/chat',
      '/v1/browser/e2b/session/human-ticket',
    ]);
    expect(paths, isNot(contains('/v1/app/actions/resolve')));
    expect(find.textContaining('E2B verificado: sí'), findsOneWidget);
  });
  testWidgets('supervisar an explicit HTTPS URL routes to E2B and displays Live View button',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], 'Supervisa https://example.com');
        return http.Response(jsonEncode({
          'answer': 'La navegación supervisada está lista.',
          'conversation_id': 'conversation-supervise-test',
          'provider': 'e2b',
          'browser': 'chromium',
          'session_id': '00000000-0000-4000-8000-000000000002',
          'e2b_verified': true,
        }), 200);
      }
      if (request.url.path == '/v1/browser/e2b/session/human-ticket') {
        return http.Response(jsonEncode({
          'human_control_url':
              'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/v1/browser/e2b/human-control#ticket=test-ticket',
        }), 201);
      }
      return http.Response(jsonEncode({'error': 'unexpected_route'}), 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));

    await tester.enterText(
      find.byKey(const ValueKey('sara-chat-composer')),
      'Supervisa https://example.com',
    );
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(paths, [
      '/v1/chat',
      '/v1/browser/e2b/session/human-ticket',
    ]);
    expect(paths, isNot(contains('/v1/app/actions/resolve')));
    expect(find.byKey(const ValueKey('sara-open-desktop-live-view')), findsOneWidget);
    expect(find.text('Abrir Live View'), findsOneWidget);
  });

}
