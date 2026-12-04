import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  const sessionId = '00000000-0000-4000-8000-000000000123';

  group('Sara InstaBox VNC Live View contract', () {
    test('accepts only an owner-bound, short-lived, HTTPS control URL', () {
      final now = DateTime.utc(2026, 12, 3, 12);
      final valid = <String, dynamic>{
        'session_id': sessionId,
        'stream_url': 'https://desktop.instabox.sh/watch?token=private',
        'expires_at': now.add(const Duration(minutes: 15)).toIso8601String(),
        'view_only': false,
        'transport': 'instabox_official_desktop',
      };
      expect(
        SaraDesktopSessionScreen.parseDesktopStreamResponse(
          valid,
          expectedSessionId: sessionId,
          now: now,
        ),
        isNotNull,
      );
      expect(
        SaraDesktopSessionScreen.parseDesktopStreamResponse(
          {...valid, 'view_only': true},
          expectedSessionId: sessionId,
          now: now,
        ),
        isNull,
      );
      expect(
        SaraDesktopSessionScreen.parseDesktopStreamResponse(
          {...valid, 'session_id': '00000000-0000-4000-8000-000000000124'},
          expectedSessionId: sessionId,
          now: now,
        ),
        isNull,
      );
      expect(
        SaraDesktopSessionScreen.parseDesktopStreamResponse(
          {...valid, 'expires_at': now.subtract(const Duration(seconds: 1)).toIso8601String()},
          expectedSessionId: sessionId,
          now: now,
        ),
        isNull,
      );
      expect(
        SaraDesktopSessionScreen.parseDesktopStreamResponse(
          {...valid, 'stream_url': 'http://desktop.instabox.sh/watch'},
          expectedSessionId: sessionId,
          now: now,
        ),
        isNull,
      );
    });

    test('rejects expired or excessively long VNC grants', () {
      final now = DateTime.utc(2026, 12, 3, 12);
      final base = <String, dynamic>{
        'session_id': sessionId,
        'stream_url': 'https://desktop.instabox.sh/watch?token=private',
        'view_only': false,
        'transport': 'instabox_official_desktop',
      };
      expect(
        SaraDesktopSessionScreen.parseDesktopStreamResponse(
          {...base, 'expires_at': now.add(const Duration(hours: 2)).toIso8601String()},
          expectedSessionId: sessionId,
          now: now,
        ),
        isNull,
      );
    });
  });
}
