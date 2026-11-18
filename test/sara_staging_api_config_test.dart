import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_tasks_screen.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_web_credentials_screen.dart';

void main() {
  testWidgets('Sara tasks can use the exact Staging Worker on Android and iOS builds',
      (tester) async {
    Uri? requestedUri;
    final client = MockClient((request) async {
      requestedUri = request.url;
      return http.Response(jsonEncode({'tasks': []}), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraTasksScreen(
          baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
          enablePushNotifications: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(requestedUri?.host, 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
    expect(requestedUri?.path, '/v1/tasks');
    expect(find.text('Todavía no tienes tareas.'), findsOneWidget);
  });

  testWidgets('Sara rejects an unrecognized API host before sending credentials',
      (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response(jsonEncode({'tasks': []}), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraTasksScreen(
          baseUri: Uri.parse('https://example.com'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
          enablePushNotifications: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.textContaining('Worker HTTPS oficial'), findsOneWidget);
  });

  testWidgets('Sara API credentials use the Staging Worker and load provider requests',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      expect(request.url.host, 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
      paths.add(request.url.path);
      final payload = switch (request.url.path) {
        '/v1/credentials' => {'credentials': <dynamic>[]},
        '/v1/integrations/api' => {'integrations': <dynamic>[]},
        '/v1/integrations/api-requests' => {'requests': <dynamic>[]},
        '/v1/integrations/api-providers' => {'providers': <dynamic>[]},
        _ => <String, dynamic>{},
      };
      return http.Response(jsonEncode(payload), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraWebCredentialsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.pumpAndSettle();

    expect(paths, containsAll([
      '/v1/credentials',
      '/v1/integrations/api',
      '/v1/integrations/api-requests',
      '/v1/integrations/api-providers',
    ]));
    await tester.scrollUntilVisible(
      find.text('Solicitudes de proveedores API'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Solicitudes de proveedores API'), findsOneWidget);
  });

  testWidgets('saved credentials remain visible when auxiliary API endpoints return 404',
      (tester) async {
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/v1/credentials':
          return http.Response(jsonEncode({
            'credentials': [
              {'id': 'site-1', 'label': 'Mi sitio', 'origin': 'https://example.com'}
            ]
          }), 200);
        case '/v1/integrations/api':
          return http.Response(jsonEncode({
            'integrations': [
              {'id': 'api-1', 'name': 'GitLab', 'base_url': 'https://gitlab.com/api/v4'}
            ]
          }), 200);
        case '/v1/integrations/api-requests':
        case '/v1/integrations/api-providers':
          return http.Response(jsonEncode({'error': 'not_found'}), 404);
        default:
          return http.Response(jsonEncode({'error': 'unexpected_path'}), 404);
      }
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraWebCredentialsScreen(
        uid: 'test-user',
        baseUri: Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Mi sitio'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('GitLab'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('GitLab'), findsOneWidget);
    expect(find.textContaining('not_found'), findsNothing);
  });
}
