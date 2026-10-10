import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_media_upload.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_message_schema.dart';

void main() {
  const uid = 'firebase-user-7';
  final project = Uri.parse(chatMediaSupabaseProjectUrl);
  final storagePath =
      'users/$uid/media/550e8400-e29b-41d4-a716-446655440000/550e8400-e29b-41d4-a716-446655440001.jpg';

  Map<String, Object?> response({
    String? path,
    String? signedUrl,
    String mimeType = 'image/jpeg',
    int maxUploadBytes = maxChatMediaBytes,
  }) => {
        'storagePath': path ?? storagePath,
        'signedUrl': signedUrl ??
            '/storage/v1/object/upload/sign/chat-media/$storagePath?token=mock-signed-token',
        'mimeType': mimeType,
        'maxUploadBytes': maxUploadBytes,
      };

  test('accepts Beta chat-media signed grant scoped to the authenticated UID', () {
    final permission = parseChatMediaUploadPermission(
      response: response(),
      ownerUid: uid,
      expectedMimeType: 'image/jpeg',
      projectUrl: project,
    );

    expect(permission.storagePath, storagePath);
    expect(permission.signedUrl.host, project.host);
    expect(permission.signedUrl.queryParameters['token'], 'mock-signed-token');
    expect(permission.maxUploadBytes, maxChatMediaBytes);
  });

  test('rejects another user path and an external upload host', () {
    expect(
      () => parseChatMediaUploadPermission(
        response: response(path: storagePath.replaceFirst(uid, 'other-user')),
        ownerUid: uid,
        expectedMimeType: 'image/jpeg',
        projectUrl: project,
      ),
      throwsFormatException,
    );
    expect(
      () => parseChatMediaUploadPermission(
        response: response(
          signedUrl:
              'https://uploads.attacker.test/storage/v1/object/upload/sign/chat-media/$storagePath?token=x',
        ),
        ownerUid: uid,
        expectedMimeType: 'image/jpeg',
        projectUrl: project,
      ),
      throwsFormatException,
    );
  });

  test('writes Beta-compatible image/video fields and requires real preview URLs', () {
    final image = betaChatAttachmentMessage(
      messageId: 'msg-image',
      channelId: 'room-1',
      senderName: 'Cris',
      senderEmail: 'cris@example.test',
      caption: '',
      timestamp: 123,
      mediaType: 'image',
      mediaUrl: 'https://cdn.example.test/original.jpg',
      mediaThumbnail: 'https://cdn.example.test/original.jpg',
    );
    expect(image['firestoreId'], 'msg-image');
    expect(image['channelId'], 'room-1');
    expect(image['mediaType'], 'image');
    expect(image['mediaThumbnail'], image['mediaUrl']);
    expect(image['text'], '📷 Foto adjunta');
    expect(image['deliveryStatus'], 'enviado');
    expect(image['sentTimestamp'], 123);

    final video = betaChatAttachmentMessage(
      messageId: 'msg-video',
      channelId: 'room-1',
      senderName: 'Cris',
      senderEmail: 'cris@example.test',
      caption: 'Clip',
      timestamp: 456,
      mediaType: 'video',
      mediaUrl: 'https://cdn.example.test/original.mp4',
      mediaThumbnail: 'https://cdn.example.test/frame.jpg',
    );
    expect(video['mediaType'], 'video');
    expect(video['mediaUrl'], 'https://cdn.example.test/original.mp4');
    expect(video['mediaThumbnail'], 'https://cdn.example.test/frame.jpg');
    expect(video['text'], 'Clip');
    expect(
      () => betaChatAttachmentMessage(
        messageId: 'msg-video',
        channelId: 'room-1',
        senderName: 'Cris',
        senderEmail: 'cris@example.test',
        caption: '',
        timestamp: 1,
        mediaType: 'video',
        mediaUrl: 'https://cdn.example.test/original.mp4',
        mediaThumbnail: '',
      ),
      throwsArgumentError,
    );
  });

  test('rejects a mismatched MIME type, malformed path, or oversized grant', () {
    for (final invalidResponse in [
      response(mimeType: 'video/mp4'),
      response(path: 'users/$uid/media/../../outside.jpg'),
      response(maxUploadBytes: maxChatMediaBytes + 1),
    ]) {
      expect(
        () => parseChatMediaUploadPermission(
          response: invalidResponse,
          ownerUid: uid,
          expectedMimeType: 'image/jpeg',
          projectUrl: project,
        ),
        throwsFormatException,
      );
    }
  });
}
