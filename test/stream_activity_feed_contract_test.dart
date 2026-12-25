import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/stream_activity_feed_bridge.dart';
import 'package:omnistudio_flutter_prototype/social/stream_activity_feed_screen.dart';

void main() {
  test('Stream Activity upload size gate accepts files up to 100 MiB', () {
    expect(isStreamActivityMediaSizeAllowed(1), isTrue);
    expect(isStreamActivityMediaSizeAllowed(maxStreamActivityMediaBytes), isTrue);
    expect(isStreamActivityMediaSizeAllowed(maxStreamActivityMediaBytes + 1), isFalse);
    expect(isStreamActivityMediaSizeAllowed(0), isFalse);
    expect(isStreamActivityMediaSizeAllowed(-1), isFalse);
  });

  test('Stream FCM provider name is accepted only if explicitly configured', () {
    expect(normalizeStreamFcmProviderName(' Omnistudio '), 'Omnistudio');
    expect(normalizeStreamFcmProviderName(''), isNull);
    expect(normalizeStreamFcmProviderName('../bad'), isNull);
    expect(normalizeStreamFcmProviderName('with spaces'), isNull);
    expect(normalizeStreamFcmProviderName('Omnistudio'), 'Omnistudio');
  });
}

