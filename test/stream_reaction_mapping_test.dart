import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/stream_chat_bridge.dart';
import 'package:omnistudio_flutter_prototype/chat/stream_chat_reaction_bar.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';

void main() {
  test('message reaction picker toggles selected reaction without losing another choice', () {
    expect(toggleChatMessageReaction('', '❤️'), '❤️');
    expect(toggleChatMessageReaction('❤️', '❤️'), '');
    expect(toggleChatMessageReaction('❤️', '😂'), '😂');
  });

  test('Stream reaction groups are mapped to the existing chat bubble summary', () {
    expect(
      streamReactionSummary({
        '👍': ReactionGroup(count: 3),
        '❤️': ReactionGroup(count: 2),
        '😂': ReactionGroup(count: 0),
      }),
      '👍 3  ❤️ 2',
    );
    expect(streamReactionSummary(null), isEmpty);
    expect(streamReactionSummary({}), isEmpty);
  });

  test('Stream audio metadata maps duration and normalized waveform safely', () {
    expect(streamAudioDurationMs(1250.8), 1250);
    expect(streamAudioDurationMs(-1), 0);
    expect(streamAudioDurationMs('1250'), 0);
    expect(streamAudioWaveform([0, 0.25, 1]), [0, 0.25, 1]);
    expect(streamAudioWaveform([0, 1.1]), isEmpty);
    expect(streamAudioWaveform(null), isEmpty);
  });

  test('latest Stream reactions retain their user IDs for legacy message UI', () {
    final mapped = streamReactionByUid([
      Reaction(type: 'love', userId: 'user-a'),
      Reaction(type: 'like', userId: 'user-b'),
      Reaction(type: 'wow'),
    ]);

    expect(mapped, {'user-a': 'love', 'user-b': 'like'});
  });
}
