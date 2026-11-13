import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_tasks_screen.dart';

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
}
