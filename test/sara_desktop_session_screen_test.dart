import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  const sessionId = '00000000-0000-4000-8000-000000000123';

  test('accepts only a short-lived HTTPS VNC URL for the same owner session', () {
    final now = DateTime.utc(2026, 12, 3, 12);
    final accepted = SaraDesktopSessionScreen.parseDesktopStreamResponse(
      {
        'session_id': sessionId,
        'stream_url': 'https://desktop.instabox.sh/watch?token=private',
        'expires_at': now.add(const Duration(minutes: 10)).toIso8601String(),
        'view_only': false,
        'transport': 'instabox_official_desktop',
      },
      expectedSessionId: sessionId,
      now: now,
    );
    expect(accepted?.host, 'desktop.instabox.sh');
    expect(accepted?.queryParameters['token'], 'private');

    final wrongOwner = SaraDesktopSessionScreen.parseDesktopStreamResponse(
      {
        'session_id': '00000000-0000-4000-8000-000000000124',
        'stream_url': 'https://desktop.instabox.sh/watch?token=private',
        'expires_at': now.add(const Duration(minutes: 10)).toIso8601String(),
        'view_only': false,
        'transport': 'instabox_official_desktop',
      },
      expectedSessionId: sessionId,
      now: now,
    );
    expect(wrongOwner, isNull);

    final insecure = SaraDesktopSessionScreen.parseDesktopStreamResponse(
      {
        'session_id': sessionId,
        'stream_url': 'http://desktop.instabox.sh/watch',
        'expires_at': now.add(const Duration(minutes: 10)).toIso8601String(),
        'view_only': false,
        'transport': 'instabox_official_desktop',
      },
      expectedSessionId: sessionId,
      now: now,
    );
    expect(insecure, isNull);
  });

  testWidgets('embeds official InstaBox VNC and hands the same session back to Sara',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final actions = <String>[];
    final inputs = <Map<String, dynamic>>[];
    Uri? openedVncUrl;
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
        case 'desktop_stream':
          return http.Response(jsonEncode({
            'ok': true,
            'session_id': sessionId,
            'stream_url': 'https://desktop.instabox.sh/watch?token=private',
            'expires_at': DateTime.now()
                .add(const Duration(minutes: 10))
                .toUtc()
                .toIso8601String(),
            'view_only': false,
            'transport': 'instabox_official_desktop',
          }), 200);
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
        vncViewBuilder: (uri) {
          openedVncUrl = uri;
          return ColoredBox(
            key: const ValueKey('test-instabox-vnc-viewer'),
            color: Colors.black,
            child: Text(uri.host),
          );
        },
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('sara-playwright-reconnect')));
    await tester.pumpAndSettle();

    expect(actions.take(3), ['status', 'manual_start', 'desktop_stream']);
    expect(openedVncUrl?.host, 'desktop.instabox.sh');
    expect(openedVncUrl?.queryParameters['token'], 'private');
    expect(find.byKey(const ValueKey('test-instabox-vnc-viewer')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-playwright-live-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-playwright-live-audio')), findsOneWidget);
    expect(find.text('Sitio solicitado: accounts.google.com'), findsOneWidget);
    expect(find.text(sessionId), findsNothing);

    final sessionScrollable = find.descendant(
      of: find.byKey(const ValueKey('sara-playwright-session-list')),
      matching: find.byType(Scrollable),
    ).first;
    final keyboardField = find.byKey(const ValueKey('sara-playwright-manual-text'));
    await tester.scrollUntilVisible(keyboardField, 300, scrollable: sessionScrollable);
    await tester.tap(keyboardField);
    await tester.enterText(keyboardField, 'hola');
    final sendText = find.byKey(const ValueKey('sara-playwright-send-text'));
    await tester.scrollUntilVisible(sendText, 300, scrollable: sessionScrollable);
    await tester.tap(sendText);
    await tester.pumpAndSettle();
    expect(
      inputs.any((input) => input['type'] == 'text' && input['text'] == 'hola'),
      isTrue,
    );

    final resume = find.byKey(const ValueKey('sara-playwright-resume-sara'));
    await tester.scrollUntilVisible(resume, 300, scrollable: sessionScrollable);
    await tester.tap(resume);
    await tester.pumpAndSettle();

    expect(actions.last, 'manual_resume');
    expect(find.byKey(const ValueKey('test-instabox-vnc-viewer')), findsNothing);
    expect(find.text('Sara recuperó el control de Firefox en la misma sesión.'), findsOneWidget);
  });
}
