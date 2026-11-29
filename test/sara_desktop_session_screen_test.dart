import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  testWidgets('Live View uses the existing Freestyle Playwright session and safe manual handoff',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    const sessionId = '00000000-0000-4000-8000-000000000123';
    final actions = <String>[];
    final manualInputs = <Map<String, dynamic>>[];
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
        case 'turn_credentials':
          return http.Response(jsonEncode({
            'ok': true,
            'session_id': sessionId,
            'iceServers': [
              {'urls': ['stun:stun.relay.metered.ca:80']},
              {
                'urls': ['turn:standard.relay.metered.ca:443'],
                'username': 'test-user',
                'credential': 'test-password',
              },
            ],
          }), 200);
        case 'stream':
          final png = base64.decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/F2sAAAAASUVORK5CYII=',
          );
          final frameHeaders = ascii.encode(
            '--frame\r\nContent-Type: image/png\r\nContent-Length: ${png.length}\r\n\r\n',
          );
          return http.Response.bytes(
            [...frameHeaders, ...png, 13, 10],
            200,
            headers: {'content-type': 'multipart/x-mixed-replace; boundary=frame'},
          );
        case 'manual_input':
          manualInputs.add(Map<String, dynamic>.from(body['input'] as Map));
          return http.Response(jsonEncode({
            'ok': true,
            'accepted': true,
            'session_id': 'remote-browser-session-id',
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
        autoStartLiveView: false,
        enableWebRtc: false,
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('sara-playwright-reconnect')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 500));

    expect(actions.take(3), ['status', 'manual_start', 'stream']);
    expect(find.byKey(const ValueKey('sara-playwright-live-screenshot')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-playwright-live-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-playwright-live-audio')), findsOneWidget);
    final liveViewSize = tester.getSize(find.byKey(const ValueKey('sara-playwright-live-view')));
    expect(liveViewSize.width / liveViewSize.height, closeTo(1440 / 900, 0.01));
    expect(find.text('Sitio solicitado: accounts.google.com'), findsOneWidget);
    expect(find.text(sessionId), findsNothing);
    expect(find.text('Freestyle · Chromium · Playwright'), findsNothing);

    final viewport = find.byKey(const ValueKey('sara-playwright-live-view'));
    await tester.tap(viewport);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(manualInputs.any((input) => input['type'] == 'mouse'), isTrue);
    expect(find.text('El servidor no confirmó la misma sesión de navegador.'), findsNothing);

    // Android IME proxy sends incremental text to the currently focused remote field.
    final keyboardField = find.byKey(const ValueKey('sara-playwright-manual-text'));
    await tester.ensureVisible(keyboardField);
    await tester.tap(keyboardField);
    await tester.showKeyboard(keyboardField);
    expect(
      tester.widget<TextField>(keyboardField).focusNode?.hasFocus,
      isTrue,
      reason: 'El campo remoto debe tener el foco antes de simular el teclado',
    );
    final textField = tester.widget<TextField>(keyboardField);
    // Simulate the Android IME editing-value update at the controller layer.
    // This exercises the same listener used by real TextField edits.
    textField.controller!.value = const TextEditingValue(
      text: 'hola',
      selection: TextSelection.collapsed(offset: 4),
    );
    expect(textField.controller?.text, 'hola');
    await tester.idle();
    // The input request is intentionally unawaited by the TextField listener;
    // pump the widget test while its mocked network round-trip completes.
    for (var i = 0; i < 20 && !manualInputs.any(
      (input) => input['type'] == 'text' && input['text'] == 'hola',
    ); i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      manualInputs.any((input) => input['type'] == 'text' && input['text'] == 'hola'),
      isTrue,
      reason: 'El texto del IME debe enviarse de inmediato: $manualInputs',
    );
    await tester.enterText(keyboardField, 'hol');
    final shortenedTextField = tester.widget<TextField>(keyboardField);
    shortenedTextField.onChanged?.call(shortenedTextField.controller!.text);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sara-key-tab')));
    await tester.tap(find.byKey(const ValueKey('sara-key-shift')));
    await tester.tap(find.byKey(const ValueKey('sara-key-left')));
    await tester.pumpAndSettle();
    expect(
      manualInputs.any((input) => input['type'] == 'text' && input['text'] == 'hola'),
      isTrue,
      reason: 'Entradas remotas recibidas: $manualInputs',
    );
    expect(manualInputs.any((input) => input['type'] == 'key' && input['key'] == 'Backspace'), isTrue);
    expect(manualInputs.any((input) => input['type'] == 'key' && input['key'] == 'Tab'), isTrue);
    expect(manualInputs.any((input) =>
        input['type'] == 'key' &&
        input['key'] == 'ArrowLeft' &&
        (input['modifiers'] as List).contains('Shift')), isTrue);

    final rect = tester.getRect(viewport);
    final scrollGesture = await tester.startGesture(
      rect.center,
      pointer: 40,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await scrollGesture.moveBy(const Offset(0, -15));
    await tester.pump(const Duration(milliseconds: 60));
    await scrollGesture.moveBy(const Offset(0, -15));
    await tester.pump(const Duration(milliseconds: 70));
    // Continuous movement should flush while the finger is still down,
    // rather than waiting for a pause/release (and at <600 calls/minute).
    expect(manualInputs.any((input) => input['type'] == 'wheel'), isTrue);
    await scrollGesture.moveBy(const Offset(0, -15));
    await tester.pump(const Duration(milliseconds: 70));
    await scrollGesture.up();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(manualInputs.where((input) => input['type'] == 'wheel').length, lessThanOrEqualTo(3));

    // Long-press, then drag: send a remote mouse drag, not page scroll.
    final longPressDrag = await tester.startGesture(
      rect.center,
      pointer: 43,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    await longPressDrag.moveBy(const Offset(36, 24));
    await tester.pump(const Duration(milliseconds: 40));
    await longPressDrag.moveBy(const Offset(24, 12));
    await tester.pump(const Duration(milliseconds: 40));
    await longPressDrag.up();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(manualInputs.any((input) => input['type'] == 'mouse_down'), isTrue);
    expect(manualInputs.any((input) => input['type'] == 'mouse_move'), isTrue);
    expect(manualInputs.any((input) => input['type'] == 'mouse_up'), isTrue);

    final firstFinger = await tester.startGesture(
      rect.center,
      pointer: 41,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    // A real pinch places both fingers before moving either one.
    final secondFinger = await tester.startGesture(
      rect.center + const Offset(24, 0),
      pointer: 42,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await firstFinger.moveBy(const Offset(-8, 0));
    await secondFinger.moveBy(const Offset(12, 0));
    await tester.pump(const Duration(milliseconds: 60));
    await secondFinger.up();
    await tester.pump();
    await firstFinger.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(manualInputs.any((input) => input['type'] == 'touch_start'), isTrue);
    final starts = manualInputs.where((input) => input['type'] == 'touch_start');
    expect(starts, isNotEmpty);
    expect(starts.any((input) => (input['points'] as List).length == 2), isTrue);
    final firstPoint = (starts.first['points'] as List).first as Map;
    expect(firstPoint['x'], closeTo(720, 1));
    expect(firstPoint['y'], closeTo(450, 1));
    expect(
      manualInputs.any((input) =>
          input['type'] == 'touch_move' &&
          (input['points'] as List).length == 2),
      isTrue,
    );
    expect(
      manualInputs.any((input) =>
          input['type'] == 'touch_end' &&
          (input['points'] as List).isEmpty),
      isTrue,
    );

    final resumeButton = find.byKey(const ValueKey('sara-playwright-resume-sara'));
    expect(resumeButton, findsOneWidget);
    expect(find.text('Continuar con Sara'), findsOneWidget);
    await tester.tap(resumeButton);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(actions, contains('manual_resume'));
    expect(actions, isNot(contains('desktop-stream')));
    expect(actions, isNot(contains('human-ticket')));
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });
}
