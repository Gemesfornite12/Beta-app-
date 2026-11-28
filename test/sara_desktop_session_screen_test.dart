import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show PointerDownEvent, PointerMoveEvent, PointerUpEvent;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  testWidgets('Live View uses the existing Freestyle Playwright session and safe manual handoff',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    const sessionId = '00000000-0000-4000-8000-000000000123';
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
          final png = base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP8z8Dwn4GBgYGJAQoAHxcCAk+Uzr4AAAAASUVORK5CYII=');
          return http.Response.bytes(png, 200, headers: {
            'content-type': 'image/png',
            'x-sara-session-id': sessionId,
          });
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
        uid: 'test-user',
        sessionId: sessionId,
        targetUrl: 'https://accounts.google.com/',
        baseUri: Uri.parse(
          'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
        ),
        client: client,
        tokenProvider: () async => 'fake-firebase-id-token',
        autoStartLiveView: true,
      ),
    ));

    // Opening Live View must attach to the supplied session, never create another.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 500));

    expect(actions.take(3), ['status', 'manual_start', 'screenshot']);
    expect(actions, isNot(contains('create')));
    expect(find.byKey(const ValueKey('sara-playwright-live-screenshot')), findsOneWidget);
    final liveView = find.byKey(const ValueKey('sara-playwright-live-view'));
    expect(liveView, findsOneWidget);

    // Tap is a mouse click; long-press plus movement is a drag.
    await tester.tap(liveView);
    await tester.pump(const Duration(milliseconds: 100));
    final drag = await tester.startGesture(tester.getCenter(liveView), pointer: 31);
    await tester.pump(const Duration(milliseconds: 500));
    await drag.moveBy(const Offset(35, 12));
    await tester.pump(const Duration(milliseconds: 80));
    await drag.up();
    await tester.pump(const Duration(milliseconds: 200));

    expect(inputs.any((input) => input['type'] == 'mouse'), isTrue);
    expect(inputs.any((input) => input['type'] == 'mouse_down'), isTrue);
    expect(inputs.any((input) => input['type'] == 'mouse_move'), isTrue);
    expect(inputs.any((input) => input['type'] == 'mouse_up'), isTrue);

    // Dispatch two independent touch pointers through Flutter's hit-test pipeline.
    // Direct pointer events avoid TestGesture's per-pointer arena lifecycle masking
    // the simultaneous contacts that the Listener must forward to Chromium.
    final center = tester.getCenter(liveView);
    final start1 = center - const Offset(24, 0);
    final start2 = center + const Offset(24, 0);
    tester.sendEventToBinding(PointerDownEvent(
      pointer: 41, position: start1, kind: PointerDeviceKind.touch,
    ));
    await tester.pump();
    tester.sendEventToBinding(PointerDownEvent(
      pointer: 42, position: start2, kind: PointerDeviceKind.touch,
    ));
    await tester.pump();
    tester.sendEventToBinding(PointerMoveEvent(
      pointer: 41, position: start1 - const Offset(12, 0),
      delta: const Offset(-12, 0), kind: PointerDeviceKind.touch,
    ));
    tester.sendEventToBinding(PointerMoveEvent(
      pointer: 42, position: start2 + const Offset(12, 0),
      delta: const Offset(12, 0), kind: PointerDeviceKind.touch,
    ));
    await tester.pump(const Duration(milliseconds: 80));
    tester.sendEventToBinding(PointerUpEvent(
      pointer: 41, position: start1 - const Offset(12, 0), kind: PointerDeviceKind.touch,
    ));
    tester.sendEventToBinding(PointerUpEvent(
      pointer: 42, position: start2 + const Offset(12, 0), kind: PointerDeviceKind.touch,
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    expect(inputs.any((input) => input['type'] == 'touch_start'), isTrue, reason: inputs.toString());
    expect(inputs.any((input) => input['type'] == 'touch_move'), isTrue, reason: inputs.toString());
    expect(inputs.any((input) => input['type'] == 'touch_end'), isTrue, reason: inputs.toString());

    // Android keyboard text is sent to the active browser page, not the chat.
    final textField = find.byKey(const ValueKey('sara-playwright-manual-text'));
    await tester.tap(textField);
    await tester.enterText(textField, 'Hola desde Android');
    await tester.tap(find.byKey(const ValueKey('sara-playwright-send-text')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(inputs.any((input) =>
      input['type'] == 'text' && input['text'] == 'Hola desde Android'), isTrue);

    final resumeButton = find.byKey(const ValueKey('sara-playwright-resume-sara'));
    expect(resumeButton, findsOneWidget);
    await tester.tap(resumeButton);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(actions, contains('manual_resume'));
    expect(actions, isNot(contains('stream')));
    expect(actions, isNot(contains('human-ticket')));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
