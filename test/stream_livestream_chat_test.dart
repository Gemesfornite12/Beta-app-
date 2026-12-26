import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/stream_livestream_chat.dart';

void main() {
  test('livestream chat uses a stable public channel ID per live call', () {
    expect(livestreamChatChannelId('live-123456-abc123'), 'live-123456-abc123');
    expect(
      () => livestreamChatChannelId('live-123456-ABC123'),
      throwsArgumentError,
    );
  });

  test('public livestream comments are trimmed and bounded', () {
    expect(normalizeLivestreamComment('  Hola a todos  '), 'Hola a todos');
    expect(normalizeLivestreamComment('   '), isNull);
    expect(normalizeLivestreamComment('x' * 501), isNull);
  });
}
