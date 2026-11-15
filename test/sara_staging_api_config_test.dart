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
        '/v1/integrations/api-providers' => {'providers': <dynamic>[], 'catalog': <dynamic>[]},
        '/v1/integrations/github' => {'connected': false},
        '/v1/integrations/gitlab' => {'connected': false},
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
    expect(paths, containsAll([
      '/v1/integrations/github',
      '/v1/integrations/gitlab',
      '/v1/integrations/slack',
      '/v1/integrations/google',
      '/v1/integrations/microsoft',
      '/v1/integrations/notion',
      '/v1/integrations/discord',
    ]));
    await tester.scrollUntilVisible(
      find.text('Conexiones oficiales OAuth'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Conexiones oficiales OAuth'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('GitLab'), findsOneWidget);
    expect(find.text('Google Workspace · Drive, Gmail y Calendar'), findsOneWidget);
    expect(find.text('Microsoft 365 · OneDrive, Outlook y Calendar'), findsOneWidget);
    expect(find.text('Notion'), findsOneWidget);
    expect(find.text('Discord · Servidores'), findsOneWidget);
    expect(find.text('Conectar'), findsNWidgets(7));
    await tester.scrollUntilVisible(
      find.text('Solicitudes de proveedores API'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Solicitudes de proveedores API'), findsOneWidget);
  });
}
