import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/private_chat_conversation.dart';
import 'package:omnistudio_flutter_prototype/chat/private_chat_request.dart';

void main() {
  group('Private chat conversation', () {
    test('uses the same stable conversation ID regardless of participant order', () {
      expect(privateChatConversationId('user-b', 'user-a'),
          privateChatConversationId('user-a', 'user-b'));
      expect(privateChatConversationId('user-b', 'user-a'), 'user-a__user-b');
    });

    test('rejects empty or identical participant UIDs', () {
      expect(() => privateChatConversationId('', 'user-a'), throwsArgumentError);
      expect(() => privateChatConversationId('user-a', 'user-a'), throwsArgumentError);
    });

    test('creates metadata only for an accepted request and includes both members', () {
      final request = PrivateChatRequest(
        requesterUid: 'user-a',
        targetUid: 'user-b',
        status: PrivateChatRequestStatus.accepted,
        message: '',
        createdAt: 100,
        updatedAt: 200,
      );
      expect(
        privateChatConversationMetaPayload(request: request, timestamp: 300),
        {
          'participantA': 'user-a',
          'participantB': 'user-b',
          'members': {'user-a': true, 'user-b': true},
          'createdAt': 300,
          'updatedAt': 300,
        },
      );
    });

    test('does not create a conversation for pending or rejected requests', () {
      for (final status in [
        PrivateChatRequestStatus.pending,
        PrivateChatRequestStatus.rejected,
      ]) {
        final request = PrivateChatRequest(
          requesterUid: 'user-a',
          targetUid: 'user-b',
          status: status,
          message: '',
          createdAt: 100,
          updatedAt: 200,
        );
        expect(
          () => privateChatConversationMetaPayload(request: request, timestamp: 300),
          throwsStateError,
        );
      }
    });

    test('validates private text message content and size', () {
      expect(
        privateChatMessagePayload(senderUid: 'user-a', text: ' Hola ', timestamp: 400),
        {'senderUid': 'user-a', 'text': 'Hola', 'timestamp': 400},
      );
      expect(
        () => privateChatMessagePayload(senderUid: 'user-a', text: '  ', timestamp: 400),
        throwsArgumentError,
      );
      expect(
        () => privateChatMessagePayload(senderUid: 'user-a', text: List.filled(4001, 'x').join(), timestamp: 400),
        throwsArgumentError,
      );
    });

    test('persists and validates thread parent references', () {
      expect(privateChatMessagePayload(senderUid: 'user-a', text: 'Respuesta', timestamp: 500, parentId: 'parent-1'), {'senderUid': 'user-a', 'text': 'Respuesta', 'timestamp': 500, 'parentId': 'parent-1'});
      final reply = PrivateChatMessage.fromMap('reply-1', {'senderUid': 'user-a', 'text': 'Respuesta', 'timestamp': 500, 'parentId': 'parent-1'});
      expect(reply.parentId, 'parent-1');
      expect(() => privateChatMessagePayload(senderUid: 'user-a', text: 'x', timestamp: 500, parentId: ' '), throwsArgumentError);
      expect(() => PrivateChatMessage.fromMap('reply-1', {'senderUid': 'user-a', 'text': 'x', 'timestamp': 500, 'parentId': 'reply-1'}), throwsFormatException);
    });


    test('parses attachment-only private messages and preserves media metadata', () {
      final message = PrivateChatMessage.fromMap('photo-1', {
        'senderUid': 'user-a',
        'text': '',
        'timestamp': 600,
        'mediaType': 'image',
        'mediaUrl': 'https://media.example/photo.jpg',
        'mediaThumbnail': 'https://media.example/photo-thumb.jpg',
        'fileName': 'photo.jpg',
      });
      expect(message.text, isEmpty);
      final rendered = privateChatMessageToChatMessage(message, 'user-a__user-b');
      expect(rendered.mediaType, 'image');
      expect(rendered.mediaUrl, 'https://media.example/photo.jpg');
      expect(rendered.mediaThumbnail, 'https://media.example/photo-thumb.jpg');
      expect(rendered.mediaFileName, 'photo.jpg');
    });

    test('requires confirmed private conversation membership', () {
      expect(privateChatMemberUids({'user-a': true, 'user-b': true, 'user-c': false}, 'user-a'),
          ['user-a', 'user-b']);
      expect(() => privateChatMemberUids({'user-b': true}, 'user-a'), throwsStateError);
      expect(() => privateChatMemberUids(null, 'user-a'), throwsStateError);
    });

    test('parses only well-formed private messages', () {
      final message = PrivateChatMessage.fromMap('message-1', {
        'senderUid': 'user-a',
        'text': 'Hola',
        'timestamp': 400,
        'reactions': '❤️ 2',
        'reactionByUid': {'user-a': '❤️', 'user-b': '😂'},
      });
      expect(message.reactions, '❤️ 2');
      expect(message.reactionByUid, {'user-a': '❤️', 'user-b': '😂'});
      expect(message.id, 'message-1');
      expect(message.senderUid, 'user-a');
      expect(message.text, 'Hola');
      final chatMessage = privateChatMessageToChatMessage(message, 'user-a__user-b');
      expect(chatMessage.id, 'message-1');
      expect(chatMessage.channelId, 'user-a__user-b');
      expect(chatMessage.senderId, 'user-a');
      expect(chatMessage.text, 'Hola');
      expect(chatMessage.timestamp, 400);
      expect(chatMessage.reactions, '❤️ 2');
      expect(chatMessage.reactionByUid, {'user-a': '❤️', 'user-b': '😂'});
      expect(
        () => PrivateChatMessage.fromMap('message-2', {
          'senderUid': 'user-a',
          'text': '',
          'timestamp': 400,
        }),
        throwsFormatException,
      );
    });
  });
}

