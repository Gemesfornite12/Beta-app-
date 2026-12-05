import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  const sessionId = '00000000-0000-4000-8000-000000000123';
  const pngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jWQAAAABJRU5ErkJggg==';

  group('Sara authenticated Firefox frame Live View contract', () {
    test('accepts only a PNG frame from the same owner-bound session', () {
      final png = base64Decode(pngBase64);
      expect(
        SaraDesktopSessionScreen.acceptsLiveFrameResponse(
          200,
          'image/png',
          responseSessionId: sessionId,
          expectedSessionId: sessionId,
          bytes: png,
        ),
        isTrue,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveFrameResponse(
          200,
          'image/png',
          responseSessionId: '00000000-0000-4000-8000-000000000124',
          expectedSessionId: sessionId,
          bytes: png,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveFrameResponse(
          200,
          'image/jpeg',
          responseSessionId: sessionId,
          expectedSessionId: sessionId,
          bytes: png,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveFrameResponse(
          401,
          'image/png',
          responseSessionId: sessionId,
          expectedSessionId: sessionId,
          bytes: png,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveFrameResponse(
          200,
          'image/png',
          responseSessionId: sessionId,
          expectedSessionId: sessionId,
          bytes: base64Decode('AQID'),
        ),
        isFalse,
      );
    });

    test('does not accept an owner-bound image larger than the frame limit', () {
      final pngPrefix = base64Decode(pngBase64);
      final oversized = List<int>.filled(2 * 1024 * 1024 + 1, 0);
      oversized.setRange(0, pngPrefix.length, pngPrefix);
      expect(
        SaraDesktopSessionScreen.acceptsLiveFrameResponse(
          200,
          'image/png',
          responseSessionId: sessionId,
          expectedSessionId: sessionId,
          bytes: Uint8List.fromList(oversized),
        ),
        isFalse,
      );
    });
  });
}

