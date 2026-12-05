import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  const sessionId = '00000000-0000-4000-8000-000000000123';
  const pngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jWQAAAABJRU5ErkJggg==';

  test('accepts only a PNG frame for the exact authenticated session', () {
    final png = base64Decode(pngBase64);
    expect(SaraDesktopSessionScreen.acceptsLiveFrameResponse(
      200,
      'image/png',
      responseSessionId: sessionId,
      expectedSessionId: sessionId,
      bytes: png,
    ), isTrue);
    expect(SaraDesktopSessionScreen.acceptsLiveFrameResponse(
      200,
      'image/png',
      responseSessionId: 'another-session',
      expectedSessionId: sessionId,
      bytes: png,
    ), isFalse);
    expect(SaraDesktopSessionScreen.acceptsLiveFrameResponse(
      200,
      'image/png',
      responseSessionId: sessionId,
      expectedSessionId: sessionId,
      bytes: Uint8List.fromList([1, 2, 3]),
    ), isFalse);
    expect(SaraDesktopSessionScreen.acceptsLiveFrameResponse(
      401,
      'application/json',
      responseSessionId: sessionId,
      expectedSessionId: sessionId,
      bytes: png,
    ), isFalse);
  });

  testWidgets('shows authenticated Firefox frames and returns the same session to Sara',
      (tester) async {
    final actions = <String>[];
    final inputs = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/browser/playwright/session');
      expect(request.method, 'POST');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['session_id'], sessionId);
      final action = body['action'] as String;
      actions.add(action);
      switch (action) {
        case 'status':
          return http.Response(jsonEncode({
            'ok': true,
            'session_id': sessionId,
            'state': 'ai',
          }), 200);
        case 'manual_start':
          return http.Response(jsonEncode({
            'ok': true,
            'session_id': sessionId,
            'state': 'human',
          }), 200);
        case 'screenshot':
          return http.Response.bytes(
            base64Decode(pngBase64),
            200,
            headers: {
              'content-type': 'image/png',
              'x-sara-session-id': sessionId,
            },
          );
        case 'manual_input':
          inputs.add(Map<String, dynamic>.from(body['input'] as Map));
          return http.Response(jsonEncode({
            'ok': true,
            'accepted': true,
            'session_id': sessionId,
          }), 200);
        case 'manual_resume':
          return http.Response(jsonEncode({
            'ok': true,
            'session_id': sessionId,
            'state': 'ai',
            'same_session': true,
          }), 200);
        default:
          return http.Response(jsonEncode({'error': 'unexpected_action'}), 400);
      }
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraDesktopSessionScreen(
        uid: 'firebase-owner',
        sessionId: sessionId,
        targetUrl: 'https://accounts.google.com/',
        baseUri: Uri.parse(
          'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
        ),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
        autoStartLiveView: false,
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('sara-playwright-reconnect')));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    expect(actions.take(3), ['status', 'manual_start', 'screenshot']);
    expect(actions, isNot(contains('desktop_stream')));
    expect(find.byKey(const ValueKey('sara-playwright-live-frame')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-playwright-live-view')), findsOneWidget);
    expect(find.text('accounts.google.com'), findsOneWidget);
    expect(find.text(sessionId), findsNothing);

    final keyboardField = find.byKey(const ValueKey('sara-playwright-manual-text'));
    expect(keyboardField, findsOneWidget);
    await tester.enterText(keyboardField, 'hola');
    await tester.tap(find.byKey(const ValueKey('sara-playwright-send-text')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(
      inputs.any((input) => input['type'] == 'text' && input['text'] == 'hola'),
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('sara-playwright-resume-sara')));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    expect(actions.last, 'manual_resume');
    expect(find.byKey(const ValueKey('sara-playwright-live-frame')), findsNothing);
    expect(find.text('Sara recuperó el control de Firefox en la misma sesión.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
