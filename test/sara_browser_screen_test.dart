import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_browser_screen.dart';

void main() {
  testWidgets('Gmail signup preset prepares a supervised registration task', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SaraBrowserScreen(
        uid: 'test-user',
        tokenProvider: () async => 'firebase-test-token',
      ),
    ));

    await tester.tap(find.text('Preparar registro de Gmail'));
    await tester.pump();

    final url = tester.widget<TextField>(
      find.byKey(const ValueKey('sara-browser-url')),
    );
    final scope = tester.widget<TextField>(
      find.byKey(const ValueKey('sara-browser-scope')),
    );
    expect(url.controller!.text, 'https://accounts.google.com/signup');
    expect(scope.controller!.text, contains('crear una cuenta de Google para Gmail'));
    expect(scope.controller!.text, contains('No introduzcas contraseñas ni códigos'));
    expect(scope.controller!.text, contains('autorización explícita'));
    expect(find.text('Hacerlo por mí'), findsOneWidget);
  });

  testWidgets('signup approval requires explicit confirmation and calls owner API', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v1/browser/sessions' && request.method == 'POST') {
        return http.Response(jsonEncode({
          'session_id': '11111111-1111-4111-8111-111111111111',
          'url': 'https://accounts.google.com/signup',
          'title': 'Create your Google Account',
          'live_view_url': 'https://live.browser.run/session',
        }), 201);
      }
      if (request.url.path.endsWith('/approve-signup')) {
        return http.Response(jsonEncode({
          'status': 'approved_for_manual_submission',
          'approval_id': '22222222-2222-4222-8222-222222222222',
        }), 201);
      }
      if (request.url.path.endsWith('/sessions/11111111-1111-4111-8111-111111111111')) {
        return http.Response(jsonEncode({
          'url': 'https://accounts.google.com/signup',
          'title': 'Create your Google Account',
          'live_view_url': 'https://live.browser.run/session',
        }), 200);
      }
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraBrowserScreen(
        uid: 'test-user',
        baseUri: Uri.parse(SaraBrowserScreen.stagingApiBaseUrl),
        client: client,
        tokenProvider: () async => 'firebase-test-token',
      ),
    ));
    await tester.tap(find.text('Preparar registro de Gmail'));
    await tester.pump();
    await tester.tap(find.text('Iniciar navegación'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Revisar y aprobar envío final'));
    await tester.pumpAndSettle();
    expect(find.text('Aprobar este envío'), findsOneWidget);
    await tester.tap(find.text('Aprobar este envío'));
    await tester.pumpAndSettle();

    final approvalRequest = requests.firstWhere((r) => r.url.path.endsWith('/approve-signup'));
    expect(approvalRequest.headers['authorization'], 'Bearer firebase-test-token');
    expect(jsonDecode(approvalRequest.body), {
      'provider': 'google',
      'confirmation': 'CREAR CUENTA',
    });
    expect(find.textContaining('pulsa tú mismo el botón final'), findsOneWidget);
  });
}
