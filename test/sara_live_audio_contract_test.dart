import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_desktop_session_screen.dart';

void main() {
  group('Sara Live View Staging audio contract', () {
    test('requests the MP3 action exposed by the Staging Worker', () {
      expect(SaraDesktopSessionScreen.liveAudioAction, 'audio_stream');
      expect(SaraDesktopSessionScreen.liveAudioMimeType, 'audio/mpeg');
    });

    test('accepts only a successful MPEG audio stream response', () {
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(200, 'audio/mpeg'),
        isTrue,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(200, 'audio/mpeg; charset=binary'),
        isTrue,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(200, 'audio/webm'),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(502, 'audio/mpeg'),
        isFalse,
      );
      expect(
        SaraDesktopSessionScreen.acceptsLiveAudioResponse(200, null),
        isFalse,
      );
    });
  });
}
