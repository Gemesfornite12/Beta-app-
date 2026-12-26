import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/group_chat.dart';
import 'package:omnistudio_flutter_prototype/chat/private_chat_conversation.dart';

void main() {
  group('private and group media message contracts', () {
    test('private attachment payload preserves URL, preview and filename', () {
      expect(
        privateChatMessagePayload(
          senderUid: 'user-a',
          text: '',
          timestamp: 900,
          mediaType: 'image',
          mediaUrl: 'https://media.example/photo.jpg',
          mediaThumbnail: 'https://media.example/photo-preview.jpg',
          fileName: 'photo.jpg',
        ),
        {
          'senderUid': 'user-a',
          'text': '',
          'timestamp': 900,
          'mediaType': 'image',
          'mediaUrl': 'https://media.example/photo.jpg',
          'mediaThumbnail': 'https://media.example/photo-preview.jpg',
          'fileName': 'photo.jpg',
        },
      );
    });

    test('private voice payload preserves duration and bounded waveform', () {
      final payload = privateChatMessagePayload(
        senderUid: 'user-a',
        text: '',
        timestamp: 901,
        mediaType: 'audio',
        mediaUrl: 'https://media.example/voice.ogg',
        fileName: 'voice-note.ogg',
        audioDurationMs: 4200,
        audioWaveform: [0.1, 0.4, 0.8],
      );
      expect(payload['audioDurationMs'], 4200);
      expect(payload['audioWaveform'], [0.1, 0.4, 0.8]);
      expect(
        () => privateChatMessagePayload(
          senderUid: 'user-a',
          text: '',
          timestamp: 901,
          mediaType: 'audio',
          mediaUrl: 'https://media.example/voice.ogg',
          audioWaveform: [1.1],
        ),
        throwsArgumentError,
      );
    });

    test('group attachment payload preserves media metadata', () {
      expect(
        groupMessagePayload(
          senderUid: 'user-a',
          text: 'Mira',
          timestamp: 902,
          mediaType: 'video',
          mediaUrl: 'https://media.example/clip.mp4',
          mediaThumbnail: 'https://media.example/clip.jpg',
          fileName: 'clip.mp4',
        ),
        {
          'senderUid': 'user-a',
          'text': 'Mira',
          'timestamp': 902,
          'mediaType': 'video',
          'mediaUrl': 'https://media.example/clip.mp4',
          'mediaThumbnail': 'https://media.example/clip.jpg',
          'fileName': 'clip.mp4',
        },
      );
    });

    test('group voice payload rejects insecure URLs and malformed waveforms', () {
      expect(
        () => groupMessagePayload(
          senderUid: 'user-a',
          text: '',
          timestamp: 903,
          mediaType: 'audio',
          mediaUrl: 'http://media.example/voice.ogg',
          audioDurationMs: 4200,
        ),
        throwsArgumentError,
      );
      expect(
        () => groupMessagePayload(
          senderUid: 'user-a',
          text: '',
          timestamp: 903,
          mediaType: 'audio',
          mediaUrl: 'https://media.example/voice.ogg',
          audioDurationMs: 4200,
          audioWaveform: [-0.1],
        ),
        throwsArgumentError,
      );
    });
  });
}
