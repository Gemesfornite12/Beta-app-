import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_browser_screen.dart';

void main() {
  const staging = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  testWidgets('posts Firebase-authenticated read-only visit to direct E2B endpoint', (tester) async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(jsonEncode({
        'ok': true,
        'e2b_verified': true,
        'provider': 'e2b',
        'browser': 'chromium',
        'mode': 'read_only',
        'url': 'https://example.com',
        'final_url': 'https://example.com/',
        'title': 'Example Domain',
        'text': 'Example page text',
        'status': 200,
        'task_id': 'test-task-id',
        'session_id': 'test-session-id',
      }), 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraBrowserScreen(
      uid: 'test-user',
      baseUri: Uri.parse(staging),
      client: client,
      tokenProvider: () async => 'synthetic-firebase-token',
      initialUrl: 'https://example.com',
      autoVisit: true,
    )));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(captured?.method, 'POST');
    expect(captured?.url.host, Uri.parse(staging).host);
    expect(captured?.url.path, '/v1/browser/visit');
    expect(captured?.headers['authorization'], 'Bearer synthetic-firebase-token');
    expect(jsonDecode(captured!.body), {'url': 'https://example.com'});
    expect(find.text('Resultado verificado · E2B Chromium'), findsOneWidget);
    expect(find.text('Example Domain'), findsOneWidget);
    expect(find.text('Example page text'), findsOneWidget);
  });

  testWidgets('does not send Firebase token to a non-Staging host', (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraBrowserScreen(
      uid: 'test-user',
      baseUri: Uri.parse('https://example.org'),
      client: client,
      tokenProvider: () async => 'synthetic-firebase-token',
      initialUrl: 'https://example.com',
    )));
    await tester.tap(find.byKey(const ValueKey('sara-browser-visit')));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.textContaining('limitada al servidor Sara Staging'), findsOneWidget);
  });

  testWidgets('rejects a non-HTTPS target before sending a request', (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 200);
    });
    await tester.pumpWidget(MaterialApp(home: SaraBrowserScreen(
      uid: 'test-user',
      baseUri: Uri.parse(staging),
      client: client,
      tokenProvider: () async => 'synthetic-firebase-token',
      initialUrl: 'http://example.com',
    )));
    await tester.tap(find.byKey(const ValueKey('sara-browser-visit')));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.textContaining('dirección HTTPS válida'), findsOneWidget);
  });
}
