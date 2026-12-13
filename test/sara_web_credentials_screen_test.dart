import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_web_credentials_screen.dart';

void main() {
  testWidgets('searches beyond fixed shortcuts and paginates the live Composio catalog', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      switch (request.url.path) {
        case '/v1/credentials':
          return http.Response(jsonEncode({'credentials': []}), 200);
        case '/v1/integrations/api':
          return http.Response(jsonEncode({'integrations': []}), 200);
        case '/v1/integrations/api-providers':
          return http.Response(jsonEncode({'providers': []}), 200);
        case '/v1/integrations/discovery-requests':
          return http.Response(jsonEncode({'requests': []}), 200);
        case '/v1/integrations/composio/toolkits':
          if (request.url.queryParameters['cursor'] == 'next-page') {
            return http.Response(jsonEncode({
              'items': [{'slug': 'linear', 'name': 'Linear', 'description': 'Project tracking'}],
              'next_cursor': null,
              'total_items': 2,
            }), 200);
          }
          return http.Response(jsonEncode({
            'items': [{'slug': 'airtable', 'name': 'Airtable', 'description': 'Databases'}],
            'next_cursor': 'next-page',
            'total_items': 2,
          }), 200);
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(home: SaraWebCredentialsScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
      client: client,
      tokenProvider: () async => 'firebase-test-token',
    )));
    await tester.pumpAndSettle();

    expect(find.text('Buscar plataformas en todo Composio'), findsOneWidget);
    expect(find.text('Gmail'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('credentials-composio-search')), 'airtable');
    await tester.tap(find.byKey(const ValueKey('credentials-composio-search-button')));
    await tester.pumpAndSettle();

    expect(find.text('Airtable'), findsOneWidget);
    expect(find.text('Conectar'), findsOneWidget);
    expect(find.byKey(const ValueKey('credentials-composio-load-more')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('credentials-composio-load-more')));
    await tester.pumpAndSettle();

    expect(find.text('Airtable'), findsOneWidget);
    expect(find.text('Linear'), findsOneWidget);
    expect(find.text('2 de 2 plataformas encontradas'), findsOneWidget);
    expect(requests.any((request) => request.url.queryParameters['cursor'] == 'next-page'), isTrue);
    expect(requests.every((request) =>
      request.headers['authorization'] == 'Bearer firebase-test-token'), isTrue);
  });
}
