import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_tasks_screen.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_chat_screen.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_image_analysis_screen.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_video_analysis_screen.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_web_credentials_screen.dart';

void main() {

  test('all Sara modules default to the shared Staging Worker', () {
    const staging = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
    expect(SaraImageAnalysisScreen.apiBaseUrl, staging);
    expect(SaraVideoAnalysisScreen.apiBaseUrl, staging);
    expect(SaraWebCredentialsScreen.apiBaseUrl, staging);
  });


  testWidgets('Sara explains how to connect a tool without requiring an API URL',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/v1/chat') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['web_search'], true);
        expect(body['prompt'], contains('Spotify'));
        expect(body['prompt'], contains('organizar mis listas'));
        return http.Response(jsonEncode({
          'answer': '1. Abre Spotify.\n2. Revisa los permisos que Sara necesita.',
        }), 200);
      }
      final payload = switch (request.url.path) {
        '/v1/credentials' => {'credentials': <dynamic>[]},
        '/v1/integrations/api' => {'integrations': <dynamic>[]},
        '/v1/integrations/api-providers' => {'providers': <dynamic>[]},
        '/v1/integrations/discovery-requests' => {'requests': <dynamic>[]},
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('connection-service')),
      240,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.enterText(find.byKey(const ValueKey('connection-service')), 'Spotify');
    await tester.enterText(find.byKey(const ValueKey('connection-goal')), 'organizar mis listas');
    final guideButton = find.text('Pedir a Sara una guía paso a paso');
    await tester.ensureVisible(guideButton);
    await tester.pumpAndSettle();
    await tester.tap(guideButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(paths, contains('/v1/chat'));
    expect(find.text('Guía para conectar Spotify'), findsOneWidget);
    expect(find.textContaining('Abre Spotify'), findsOneWidget);
  });


  testWidgets('provider request can be submitted without a technical API URL',
      (tester) async {
    final postedBodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/v1/integrations/discovery-requests' &&
          request.method == 'POST') {
        postedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'ok': true, 'request': {'status': 'pending'}}), 201);
      }
      final payload = switch (request.url.path) {
        '/v1/credentials' => {'credentials': <dynamic>[]},
        '/v1/integrations/api' => {'integrations': <dynamic>[]},
        '/v1/integrations/api-providers' => {'providers': <dynamic>[]},
        '/v1/integrations/discovery-requests' => {'requests': <dynamic>[]},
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
    await tester.scrollUntilVisible(
      find.text('Solicitudes de integración'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byKey(const ValueKey('provider-request-name')), 'Spotify');
    await tester.enterText(find.byKey(const ValueKey('provider-request-purpose')), 'Organizar mis listas');
    await tester.tap(find.text('Solicitar nueva integración'));
    await tester.pumpAndSettle();

    expect(postedBodies, hasLength(1));
    expect(postedBodies.single['provider_name'], 'Spotify');
    expect(postedBodies.single['purpose'], 'Organizar mis listas');
    expect(postedBodies.single.containsKey('base_url'), isFalse);
    expect(find.textContaining('revisarán cómo conectar Spotify'), findsOneWidget);
  });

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

  testWidgets('Sara rejects the Production Worker before sending credentials',
      (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response(jsonEncode({'tasks': []}), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraTasksScreen(
          baseUri: Uri.parse('https://ai-agent-ultimate.gonzalez24029.workers.dev'),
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
      '/v1/integrations/api-providers',
    ]));
    await tester.scrollUntilVisible(
      find.text('Solicitudes de integración'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Solicitudes de integración'), findsOneWidget);
  });

  testWidgets('Sara chat refuses the Production Worker before sending Firebase credentials',
      (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response(jsonEncode({'answer': 'unexpected'}), 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SaraChatScreen(
          uid: 'test-user',
          baseUri: Uri.parse('https://ai-agent-ultimate.gonzalez24029.workers.dev'),
          client: client,
          tokenProvider: () async => 'fake-firebase-id-token',
        ),
      ),
    ));
    await tester.enterText(find.byKey(const ValueKey('sara-chat-composer')), 'Hola');
    await tester.tap(find.byKey(const ValueKey('sara-chat-send')));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.textContaining('dirección del servidor de Sara no es válida'), findsOneWidget);
  });

}
