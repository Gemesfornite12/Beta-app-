import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  group('Sara Live View Metered Realtime contract', () {
    const sessionId = '00000000-0000-4000-8000-000000000123';
    const ownerId = 'firebase-user-123';
    const peerId = 'sara-android-$sessionId';
    final channel = SaraDesktopSessionScreen.meteredChannelForSession(ownerId, sessionId);

    test('derives a unique channel from the existing Playwright session ID', () {
      expect(channel, 'staging/$ownerId/sara-liveview-$sessionId');
      expect(
        SaraDesktopSessionScreen.meteredChannelForSession(
          ownerId,
          '00000000-0000-4000-8000-000000000124',
        ),
        isNot(channel),
      );
    });

    test('accepts only a correctly scoped, bounded JWT response', () {
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel, 'peer_id': peerId, 'token': List<String>.filled(160, 't').join()},
          expectedChannel: channel,
          expectedPeerId: peerId,
        ),
        isTrue,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel, 'peer_id': 'sara-chromium-$sessionId', 'token': List<String>.filled(160, 't').join()},
          expectedChannel: channel,
          expectedPeerId: peerId,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': 'staging/another-user/sara-liveview-$sessionId', 'token': List<String>.filled(160, 't').join()},
          expectedChannel: channel,
          expectedPeerId: peerId,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': 'sara-liveview-another-session', 'token': List<String>.filled(160, 't').join()},
          expectedChannel: channel,
          expectedPeerId: peerId,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel, 'token': 'short'},
          expectedChannel: channel,
          expectedPeerId: peerId,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel},
          expectedChannel: channel,
          expectedPeerId: peerId,
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          {'channel': channel, 'token': List<String>.filled(8193, 't').join()},
          expectedChannel: channel,
          expectedPeerId: peerId,
        ),
        isFalse,
      );
    });
  });
}
