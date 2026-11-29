import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  group('Sara Live View Metered Realtime contract', () {
    const sessionId = '00000000-0000-4000-8000-000000000123';
    final channel = SaraDesktopSessionScreen.meteredChannelForSession(sessionId);

    test('derives a unique channel from the existing Playwright session ID', () {
      expect(channel, 'sara-liveview-$sessionId');
      expect(
        SaraDesktopSessionScreen.meteredChannelForSession(
          '00000000-0000-4000-8000-000000000124',
        ),
        isNot(channel),
      );
    });

    test('accepts only a correctly scoped, bounded JWT response', () {
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel, 'token': 't' * 160},
          expectedChannel: channel,
        ),
        isTrue,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': 'sara-liveview-another-session', 'token': 't' * 160},
          expectedChannel: channel,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel, 'token': 'short'},
          expectedChannel: channel,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel},
          expectedChannel: channel,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel, 'token': 't' * 8193},
          expectedChannel: channel,
        ),
        isFalse,
      );
    });
  });
}
