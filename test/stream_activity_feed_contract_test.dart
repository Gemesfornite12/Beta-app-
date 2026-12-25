import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/stream_activity_feed_bridge.dart';
import 'package:omnistudio_flutter_prototype/social/stream_livestream_screen.dart';

void main() {
  test('livestream IDs are safe to share with viewers', () {
    final id = newStreamLivestreamCallId(DateTime.utc(2026), 123456);
    expect(id, matches(RegExp(r'^live-\d+-[a-z0-9]{6}

  test('Stream FCM provider name is accepted only if explicitly configured', () {
    expect(normalizeStreamFcmProviderName(' Omnistudio '), 'Omnistudio');
    expect(normalizeStreamFcmProviderName(''), isNull);
    expect(normalizeStreamFcmProviderName('../bad'), isNull);
    expect(normalizeStreamFcmProviderName('with spaces'), isNull);
    expect(normalizeStreamFcmProviderName('Omnistudio'), 'Omnistudio');
  });
}

)));
    expect(isValidStreamLivestreamCallId(id), isTrue);
    expect(isValidStreamLivestreamCallId(' live-123456-abc123 '), isFalse);
    expect(isValidStreamLivestreamCallId('live-123456-ABC123'), isFalse);
  });

  test('Stream FCM provider name is accepted only if explicitly configured', () {
    expect(normalizeStreamFcmProviderName(' Omnistudio '), 'Omnistudio');
    expect(normalizeStreamFcmProviderName(''), isNull);
    expect(normalizeStreamFcmProviderName('../bad'), isNull);
    expect(normalizeStreamFcmProviderName('with spaces'), isNull);
    expect(normalizeStreamFcmProviderName('Omnistudio'), 'Omnistudio');
  });
}

