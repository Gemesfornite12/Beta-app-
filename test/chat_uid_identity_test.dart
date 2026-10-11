import 'package:flutter_test/flutter_test.dart';

import 'package:omnistudio_flutter_prototype/chat/chat_message_schema.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';

void main() {
  group('UID-compatible chat serialization', () {
    test('new group and member payloads preserve explicit UID fields and display fields', () {
      const group = ChatChannel(
        id: 'group-1',
        name: 'Team',
        isGroup: true,
        creatorEmail: 'owner@example.test',
        creatorUid: 'uid-owner',
        members: [
          ChatGroupMember(
            uid: 'uid-owner',
            email: 'owner@example.test',
            name: 'Owner',
            role: 'owner',
          ),
          ChatGroupMember(
            uid: 'uid-member',
            email: 'member@example.test',
            name: 'Member',
          ),
        ],
      );

      final payload = group.toDatabaseMap();
      expect(payload['creatorUid'], 'uid-owner');
      expect(payload['creatorEmail'], 'owner@example.test');
      final members = payload['members']! as List<Map<String, Object?>>;
      expect(members[0]['uid'], 'uid-owner');
      expect(members[0]['email'], 'owner@example.test');
      expect(members[0]['role'], 'owner');
      expect(members[1]['uid'], 'uid-member');
    });

    test('legacy group reads tolerate missing creator and member UIDs without inference', () {
      final group = ChatChannel.fromData('legacy', {
        'name': 'Old group',
        'creatorEmail': 'owner@example.test',
        'members': [
          {'email': 'member@example.test', 'name': 'Member', 'role': 'admin'},
        ],
      });
      expect(group.creatorUid, isEmpty);
      expect(group.members.single.uid, isEmpty);
      expect(group.members.single.email, 'member@example.test');
    });

    test('text message serialization includes authenticated senderId for direct and group chats', () {
      for (final channelId in ['direct_user-a_user-b', 'group-1']) {
        final payload = betaChatTextMessage(
          messageId: 'message-1',
          channelId: channelId,
          senderId: 'auth-user-1',
          senderName: 'Cris',
          senderEmail: 'cris@example.test',
          text: 'hello',
          timestamp: 123,
        );
        expect(payload['channelId'], channelId);
        expect(payload['senderId'], 'auth-user-1');
      }
    });

    test('legacy message reads tolerate missing senderId', () {
      final message = ChatMessage.fromMap('legacy-message', 'room-1', {
        'senderEmail': 'old@example.test',
        'text': 'legacy',
        'timestamp': 321,
      });
      expect(message.senderId, isEmpty);
      expect(message.senderEmail, 'old@example.test');
    });

    test('attachment and voice-note payloads require and serialize senderId', () {
      final attachment = betaChatAttachmentMessage(
        messageId: 'attachment-1',
        channelId: 'group-1',
        senderId: 'auth-user-1',
        senderName: 'Cris',
        senderEmail: 'cris@example.test',
        caption: 'image',
        timestamp: 12,
        mediaType: 'image',
        mediaUrl: 'https://example.test/photo.jpg',
        mediaThumbnail: 'https://example.test/photo.jpg',
      );
      final voice = betaChatVoiceNoteMessage(
        messageId: 'voice-1',
        channelId: 'direct_user-a_user-b',
        senderId: 'auth-user-1',
        senderName: 'Cris',
        senderEmail: 'cris@example.test',
        timestamp: 13,
        mediaUrl: 'https://example.test/audio.ogg',
        durationMs: 1000,
        waveform: const [0.2, 0.8],
      );
      expect(attachment['senderId'], 'auth-user-1');
      expect(voice['senderId'], 'auth-user-1');
    });
  });
}
