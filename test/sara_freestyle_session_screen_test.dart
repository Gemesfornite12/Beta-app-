import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_freestyle_session_screen.dart';

void main() {
  testWidgets('manual control uses the same authenticated Playwright session',
      (tester) async {
    const sessionId = 'bf0b87b7-634b-4679-a5c2-39cd110c965d';
    final actions = <Map<String, dynamic>>[];
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p7sAAAAASUVORK5CYII=',
    );
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      actions.add(body);
      expect(request.url.path, '/v1/browser/playwright/session');
      expect(request.headers['authorization'], 'Bearer firebase-test-token');
      expect(body['session_id'], sessionId);
      switch (body['action']) {
        case 'status':
          return http.Response(jsonEncode({'ok': true, 'state': 'ai', 'session_id': sessionId}), 200);
        case 'manual_start':
          return http.Response(
            jsonEncode({'ok': true, 'state': 'human', 'session_id': sessionId}),
            200,
          );
        case 'screenshot':
          return http.Response.bytes(png, 200, headers: {'content-type': 'image/png'});
        case 'manual_input':
          return http.Response(jsonEncode({'ok': true, 'accepted': true}), 200);
        case 'close':
          return http.Response(jsonEncode({'ok': true, 'closed': true}), 200);
        case 'manual_resume':
          return http.Response(
            jsonEncode({
              'ok': true,
              'state': 'ai',
              'same_session': true,
              'session_id': sessionId,
            }),
            200,
          );
        default:
          return http.Response(jsonEncode({'error': 'unexpected_action'}), 400);
      }
    });

    await tester.pumpWidget(MaterialApp(
      home: SaraFreestyleSessionScreen(
        uid: 'firebase-user-1',
        sessionId: sessionId,
        targetUrl: 'https://example.com',
        client: client,
        tokenProvider: () async => 'firebase-test-token',
      ),
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    final takeover = tester.widget<FilledButton>(find.byKey(const ValueKey('freestyle-take-control')));
    expect(takeover.onPressed, isNotNull, reason: 'Initial Firebase-owned session status must finish loading before manual takeover.');
    await tester.ensureVisible(find.byKey(const ValueKey('freestyle-take-control')));
    await tester.tap(find.byKey(const ValueKey('freestyle-take-control')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(actions.map((a) => a['action']), contains('manual_start'),
        reason: 'Manual takeover request was not sent: $actions');
    expect(find.byKey(const ValueKey('freestyle-keyboard-input')), findsOneWidget,
        reason: 'Manual takeover did not reveal the keyboard input: $actions');
    expect(actions.map((a) => a['action']), containsAll(['manual_start', 'screenshot']));

    await tester.enterText(
      find.byKey(const ValueKey('freestyle-keyboard-input')),
      'manual test input',
    );
    await tester.tap(find.byKey(const ValueKey('freestyle-send-text')));
    await tester.pumpAndSettle();
    final input = actions.firstWhere((a) => a['action'] == 'manual_input');
    expect(input['input']['type'], 'text');
    expect(input['input']['text'], 'manual test input');

    final screenshotFinder =
        find.byKey(const ValueKey('freestyle-live-screenshot'));
    await tester.tapAt(
      tester.getCenter(screenshotFinder) + const Offset(12, 12),
    );
    await tester.pumpAndSettle();
    final mouseInput = actions.lastWhere((a) => a['action'] == 'manual_input');
    expect(mouseInput['input']['type'], 'mouse');
    expect(mouseInput['input']['x'], greaterThan(0));
    expect(mouseInput['input']['y'], greaterThan(0));

    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Clic derecho'), 250, scrollable: scrollable);
    await tester.tap(find.text('Clic derecho'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(screenshotFinder, -250, scrollable: scrollable);
    await tester.tapAt(
      tester.getCenter(screenshotFinder) + const Offset(14, 14),
    );
    await tester.pumpAndSettle();
    final rightClick = actions.lastWhere((a) => a['action'] == 'manual_input');
    expect(rightClick['input']['button'], 'right');

    await tester.drag(
      find.byKey(const ValueKey('freestyle-live-screenshot')),
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    final wheel = actions.lastWhere((a) => a['action'] == 'manual_input');
    expect(wheel['input']['type'], 'wheel');

    await tester.scrollUntilVisible(find.text('Enter'), 250, scrollable: scrollable);
    await tester.tap(find.text('Enter'));
    await tester.pumpAndSettle();
    final keyInput = actions.lastWhere((a) => a['action'] == 'manual_input');
    expect(keyInput['input']['type'], 'key');
    expect(keyInput['input']['key'], 'Enter');

    await tester.scrollUntilVisible(find.byKey(const ValueKey('freestyle-resume-sara')), 250, scrollable: scrollable);
    await tester.tap(find.byKey(const ValueKey('freestyle-resume-sara')));
    await tester.pumpAndSettle();
    final resume = actions.last;
    expect(resume['action'], 'manual_resume');
    expect(resume['session_id'], sessionId);
    expect(find.text('Sara tiene el control de esta sesión'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('freestyle-close-session')), 250, scrollable: scrollable);
    await tester.tap(find.byKey(const ValueKey('freestyle-close-session')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revocar sesión'));
    await tester.pumpAndSettle();
    expect(actions.last['action'], 'close');
    expect(find.text('Sesión cerrada · acceso revocado'), findsOneWidget);
  });
}
