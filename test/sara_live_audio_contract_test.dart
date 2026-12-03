import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  group('Sara Live View Staging audio contract', () {
    test('requests the MP3 audio action exposed by the browser session', () {
      expect(SaraDesktopSessionScreen.liveAudioAction, 'audio');
      expect(SaraDesktopSessionScreen.liveAudioMimeType, 'audio/mpeg');
    });

    test('accepts only a successful MP3 stream from the same session', () {
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(
          200,
          'audio/mpeg',
          responseSessionId: 'session-123',
          expectedSessionId: 'session-123',
        ),
        isTrue,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(
          200,
          'audio/webm; codecs=opus',
          responseSessionId: 'session-123',
          expectedSessionId: 'session-123',
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(
          200,
          'audio/mpeg',
          responseSessionId: 'other-session',
          expectedSessionId: 'session-123',
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(
          502,
          'audio/mpeg',
          responseSessionId: 'session-123',
          expectedSessionId: 'session-123',
        ),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(
          200,
          'audio/mpeg',
        ),
        isFalse,
      );
    });
  });
}

