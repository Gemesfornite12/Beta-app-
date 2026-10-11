import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_media_upload.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_message_schema.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';

void main() {
  const uid = 'firebase-user-7';
  const channelIds = ['direct_amy', 'group_school'];
  const audioPath =
      'users/$uid/media/550e8400-e29b-41d4-a716-446655440000/550e8400-e29b-41d4-a716-446655440001.ogg';

  test('accepts only the verified chat-media OGG voice-note upload grant', () {
    final permission = parseChatMediaUploadPermission(
      response: {
        'storagePath': audioPath,
        'signedUrl': '/storage/v1/object/upload/sign/chat-media/$audioPath?token=mock-token',
        'mimeType': 'audio/ogg',
        'maxUploadBytes': maxChatMediaBytes,
      },
      ownerUid: uid,
      expectedMimeType: 'audio/ogg',
      projectUrl: Uri.parse(chatMediaSupabaseProjectUrl),
    );
    expect(permission.storagePath, audioPath);
    expect(permission.mimeType, 'audio/ogg');
    expect(permission.signedUrl.queryParameters['token'], 'mock-token');
    expect(
      () => parseChatMediaUploadPermission(
        response: {
          'storagePath': audioPath,
          'signedUrl': '/storage/v1/object/upload/sign/chat-media/$audioPath?token=mock-token',
          'mimeType': 'audio/mpeg',
          'maxUploadBytes': maxChatMediaBytes,
        },
        ownerUid: uid,
        expectedMimeType: 'audio/ogg',
        projectUrl: Uri.parse(chatMediaSupabaseProjectUrl),
      ),
      throwsFormatException,
    );
  });

  test('serializes and reads voice notes in direct and group Beta channels', () {
    for (final channelId in channelIds) {
      final serialized = betaChatVoiceNoteMessage(
        messageId: 'voice-$channelId',
        channelId: channelId,
        senderId: uid,
        senderName: 'Cris',
        senderEmail: 'cris@example.test',
        timestamp: 123,
        mediaUrl: 'https://media.example.test/$channelId.ogg',
        durationMs: 5120,
        waveform: const [0.1, 0.3, 0.9, 0.4],
      );
      expect(serialized['firestoreId'], 'voice-$channelId');
      expect(serialized['mediaType'], 'audio');
      expect(serialized['text'], '🎙 Nota de voz · 00:05');
      expect(serialized['mediaUrl'], 'https://media.example.test/$channelId.ogg');
      expect(serialized['mediaThumbnail'], '');
      expect(serialized['deliveryStatus'], 'enviado');

      final parsed = ChatMessage.fromMap('key', channelId, serialized);
      expect(parsed.channelId, channelId);
      expect(parsed.mediaType, 'audio');
      expect(parsed.audioDurationMs, 5120);
      expect(parsed.audioWaveform, [0.1, 0.3, 0.9, 0.4]);
    }
  });

  test('rejects an empty file URL or invalid voice waveform', () {
    Map<String, Object?> create({String mediaUrl = 'https://media.example.test/a.ogg', List<double> waveform = const [0.4]}) =>
        betaChatVoiceNoteMessage(
          messageId: 'voice-1',
          channelId: 'direct_amy',
          senderId: uid,
          senderName: 'Cris',
          senderEmail: 'cris@example.test',
          timestamp: 123,
          mediaUrl: mediaUrl,
          durationMs: 1200,
          waveform: waveform,
        );

    expect(() => create(mediaUrl: ''), throwsArgumentError);
    expect(() => create(waveform: const [1.2]), throwsArgumentError);
    expect(() => create(waveform: List<double>.filled(49, 0.5)), throwsArgumentError);
  });
}
