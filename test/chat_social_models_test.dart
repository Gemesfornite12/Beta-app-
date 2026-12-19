import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/social/social_repository.dart';

void main() {
  test('chat channel parser keeps the existing member schema and scopes access', () {
    final channel = ChatChannel.fromData('room-7', {
      'name': 'Colegio',
      'description': 'Grupo de clase',
      'iconEmoji': '📚',
      'isGroup': true,
      'creatorEmail': 'owner@example.test',
      'members': [
        {'email': 'cris@example.test', 'name': 'Cris', 'role': 'member'},
      ],
    });

    expect(channel.id, 'room-7');
    expect(channel.name, 'Colegio');
    expect(channel.includesEmail('CRIS@example.test'), isTrue);
    expect(channel.includesEmail('other@example.test'), isFalse);
  });

  test('voice-note membership requires an explicit UID member or creator', () {
    final memberChannel = ChatChannel.fromData('uid-room', {
      'name': 'Grupo UID',
      'creatorUid': 'owner-uid',
      'membersByUid': {'member-uid': true},
      'creatorEmail': 'owner@example.test',
      'members': [
        {'email': 'legacy@example.test', 'name': 'Legacy member'},
      ],
    });
    final emailOnlyChannel = ChatChannel.fromData('legacy-room', {
      'name': 'Grupo antiguo',
      'creatorEmail': 'owner@example.test',
      'members': [
        {'email': 'member@example.test', 'name': 'Legacy member'},
      ],
    });

    expect(memberChannel.includesUid('member-uid'), isTrue);
    expect(memberChannel.includesUid('owner-uid'), isTrue);
    expect(memberChannel.includesUid('unrelated-uid'), isFalse);
    expect(memberChannel.includesUid(''), isFalse);
    expect(emailOnlyChannel.includesUid('member@example.test'), isFalse);
    expect(emailOnlyChannel.includesUid('owner@example.test'), isFalse);
  });

  test('chat message parser accepts RTDB-shaped timestamps and media fields', () {
    final message = ChatMessage.fromMap('m-1', 'room-7', {
      'firestoreId': 'beta-message-id',
      'channelId': 'room-7',
      'senderName': 'Cris',
      'senderEmail': 'cris@example.test',
      'text': 'Hola',
      'timestamp': 1234,
      'mediaType': 'video',
      'mediaThumbnail': 'thumb',
      'deliveryStatus': 'entregado',
    });

    expect(message.id, 'beta-message-id');
    expect(message.channelId, 'room-7');
    expect(message.timestamp, 1234);
    expect(message.mediaType, 'video');
    expect(message.mediaThumbnail, 'thumb');
    expect(message.deliveryStatus, 'entregado');
  });

  test('social parser preserves existing per-user post and media-path fields', () {
    final post = SocialPost.fromMap('post-8', {
      'ownerUid': 'uid-4',
      'username': 'cris',
      'displayName': 'Cristopher',
      'caption': 'Hola mundo',
      'createdAt': 5432,
      'topics': {'tecnologia': true},
      'mediaPath': 'social-test-media/posts/uid-4/post-8.jpg',
      'mediaType': 'image',
      'mediaItems': [
        {
          'mediaPath': 'social-test-media/posts/uid-4/post-8.jpg',
          'mediaType': 'image',
          'mimeType': 'image/jpeg',
        },
      ],
    });

    expect(post.id, 'post-8');
    expect(post.ownerUid, 'uid-4');
    expect(post.topics, ['tecnologia']);
    expect(post.mediaPath, 'social-test-media/posts/uid-4/post-8.jpg');
    expect(post.mediaType, 'image');
    expect(post.mediaItems.single.mimeType, 'image/jpeg');
  });
}
