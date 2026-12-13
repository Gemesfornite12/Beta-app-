import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_composio_platforms_screen.dart';

void main() {
  testWidgets('shows searchable Composio platforms and connected account catalog', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/integrations/composio/status') {
        return http.Response(jsonEncode({
          'connected_accounts': [{'toolkit': 'youtube', 'status': 'ACTIVE'}],
          'sessions': [{'toolkit': 'youtube'}],
          'discovered_tools': [
            {'toolkit': 'youtube', 'tool_slug': 'YOUTUBE_LIST_CHANNELS', 'name': 'List Channels'},
          ],
        }), 200);
      }
      if (request.url.path == '/v1/integrations/composio/toolkits') {
        return http.Response(jsonEncode({
          'items': [
            {'slug': 'youtube', 'name': 'YouTube', 'description': 'Videos and channels', 'tools_count': 50},
            {'slug': 'slack', 'name': 'Slack', 'description': 'Channels and messages', 'tools_count': 20},
          ],
        }), 200);
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(home: SaraComposioPlatformsScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();

    expect(find.text('Plataformas · Composio'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('Slack'), findsOneWidget);
    expect(find.text('youtube'), findsOneWidget);
    expect(find.textContaining('Conectada · 1 herramientas descubiertas'), findsOneWidget);
    expect(requests.any((request) => request.headers['authorization'] == 'Bearer firebase-test-token'), isTrue);
    expect(requests.any((request) => request.url.path == '/v1/integrations/composio/toolkits'), isTrue);
  });

  testWidgets('does not call Composio from a non-Staging Worker', (tester) async {
    var called = false;
    final client = MockClient((request) async {
      called = true;
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(MaterialApp(home: SaraComposioPlatformsScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://ai-agent-ultimate-api.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();

    expect(called, isFalse);
    expect(find.byKey(const ValueKey('composio-platform-error')), findsOneWidget);
  });
}
