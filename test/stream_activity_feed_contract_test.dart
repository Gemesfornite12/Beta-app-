import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/stream_activity_feed_bridge.dart';

void main() {
  test('Stream FCM provider name is accepted only if explicitly configured', () {
    expect(normalizeStreamFcmProviderName(' Omnistudio '), 'Omnistudio');
    expect(normalizeStreamFcmProviderName(''), isNull);
    expect(normalizeStreamFcmProviderName('../bad'), isNull);
    expect(normalizeStreamFcmProviderName('with spaces'), isNull);
    expect(normalizeStreamFcmProviderName('Omnistudio'), 'Omnistudio');
  });
}
