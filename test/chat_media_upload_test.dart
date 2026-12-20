import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_media_upload.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_message_schema.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';

void main() {
  const uid = 'firebase-user-7';
  final project = Uri.parse(chatMediaSupabaseProjectUrl);
  const storagePath =
      'users/$uid/media/550e8400-e29b-41d4-a716-446655440000/550e8400-e29b-41d4-a716-446655440001.jpg';

  Map<String, Object?> response({
    String? path,
    String? signedUrl,
    String mimeType = 'image/jpeg',
    int maxUploadBytes = maxChatMediaBytes,
  }) {
    final responsePath = path ?? storagePath;
    return {
      'storagePath': responsePath,
      'signedUrl': signedUrl ??
          '/storage/v1/object/upload/sign/chat-media/$responsePath?token=mock-signed-token',
      'mimeType': mimeType,
      'maxUploadBytes': maxUploadBytes,
    };
  }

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

  test('reads Beta channel metadata without changing direct or group channel IDs', () {
    final direct = ChatChannel.fromMap('direct_amy', {
      'name': 'Amy',
      'isDirect': true,
      'lastMessageText': 'Última foto',
      'lastMessageTimestamp': 900,
      'messages': {
        'm1': {
          'text': 'Última foto',
          'timestamp': 900,
          'mediaType': 'image',
          'mediaUrl': 'https://media.example.test/latest.jpg',
        },
      },
      'members': [
        {'email': 'cris@example.test'},
        {'email': 'amy@example.test'},
      ],
    });
    final group = ChatChannel.fromMap('group_school', {
      'name': 'Equipo escolar',
      'isGroup': true,
      'lastMessageText': '🎭 GIF adjunto',
      'lastMessageTimestamp': 901,
      'messages': {
        'm2': {
          'text': '🎭 GIF adjunto',
          'timestamp': 901,
          'mediaType': 'gif',
          'mediaUrl': 'https://media.example.test/latest.gif',
        },
      },
      'members': [
        {'email': 'cris@example.test'},
        {'email': 'ana@example.test'},
      ],
    });
    expect(direct.id, 'direct_amy');
    expect(direct.isDirect, isTrue);
    expect(direct.lastMessage, 'Última foto');
    expect(direct.lastMessageMediaType, 'image');
    expect(direct.lastMessagePreviewUrl, 'https://media.example.test/latest.jpg');
    expect(group.id, 'group_school');
    expect(group.isGroup, isTrue);
    expect(group.lastMessage, '🎭 GIF adjunto');
    expect(group.lastMessageMediaType, 'gif');
    expect(group.lastMessagePreviewUrl, 'https://media.example.test/latest.gif');
    expect(group.includesEmail('CRIS@example.test'), isTrue);
    final video = ChatChannel.fromMap('direct_video', {
      'name': 'Leo',
      'messages': {
        'm3': {
          'text': 'Clip',
          'timestamp': 902,
          'mediaType': 'video',
          'mediaUrl': 'https://media.example.test/clip.mp4',
          'mediaThumbnail': 'https://media.example.test/frame.jpg',
        },
      },
    });
    expect(video.lastMessagePreviewUrl, 'https://media.example.test/frame.jpg');
  });

  test('accepts GIF MIME metadata and serializes a Beta-compatible animated message', () {
    const gifPath =
        'users/$uid/media/550e8400-e29b-41d4-a716-446655440000/550e8400-e29b-41d4-a716-446655440001.gif';
    final permission = parseChatMediaUploadPermission(
      response: response(path: gifPath, mimeType: 'image/gif'),
      ownerUid: uid,
      expectedMimeType: 'image/gif',
      projectUrl: project,
    );
    expect(permission.storagePath, gifPath);
    expect(permission.mimeType, 'image/gif');

    final gif = betaChatAttachmentMessage(
      messageId: 'msg-gif',
      channelId: 'group-7',
      senderName: 'Cris',
      senderEmail: 'cris@example.test',
      caption: '',
      timestamp: 789,
      mediaType: 'gif',
      mediaUrl: 'https://cdn.example.test/animated.gif',
      mediaThumbnail: '',
    );
    expect(gif['mediaType'], 'gif');
    expect(gif['mediaUrl'], 'https://cdn.example.test/animated.gif');
    expect(gif['mediaThumbnail'], '');
    expect(gif['text'], '🎭 GIF adjunto');
    final parsed = ChatMessage.fromMap('key-gif', 'group-7', gif);
    expect(parsed.channelId, 'group-7');
    expect(parsed.mediaType, 'gif');
    expect(parsed.mediaUrl, 'https://cdn.example.test/animated.gif');
    expect(parsed.mediaThumbnail, '');

    expect(
      () => parseChatMediaUploadPermission(
        response: response(mimeType: 'image/jpeg'),
        ownerUid: uid,
        expectedMimeType: 'image/gif',
        projectUrl: project,
      ),
      throwsFormatException,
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
  test('serializes a document attachment with original filename and URL', () {
    final document = betaChatAttachmentMessage(
      messageId: 'msg-document',
      channelId: 'room-files',
      senderName: 'Cris',
      senderEmail: 'cris@example.test',
      caption: 'Informe anual',
      timestamp: 999,
      mediaType: 'document',
      mediaUrl: 'https://cdn.example.test/report.pdf',
      mediaThumbnail: '',
      fileName: 'report.pdf',
    );
    expect(document['mediaType'], 'document');
    expect(document['mediaUrl'], 'https://cdn.example.test/report.pdf');
    expect(document['fileName'], 'report.pdf');
    expect(document['text'], 'Informe anual');
    final parsed = ChatMessage.fromMap('msg-document', 'room-files', document);
    expect(parsed.mediaFileName, 'report.pdf');
    expect(parsed.mediaType, 'document');
  });

  test('accepts a signed PDF document grant from the existing chat-media bucket', () {
    const pdfPath =
        'users/$uid/media/550e8400-e29b-41d4-a716-446655440000/550e8400-e29b-41d4-a716-446655440001.pdf';
    final permission = parseChatMediaUploadPermission(
      response: response(path: pdfPath, mimeType: 'application/pdf'),
      ownerUid: uid,
      expectedMimeType: 'application/pdf',
      projectUrl: project,
    );
    expect(permission.storagePath, pdfPath);
    expect(permission.mimeType, 'application/pdf');
  });

}
