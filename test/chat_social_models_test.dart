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
      'reactions': '❤️',
      'reactionByUid': {'uid-a': '😂', 'uid-b': '😂', 'uid-c': '👍'},
    });

    expect(message.id, 'beta-message-id');
    expect(message.channelId, 'room-7');
    expect(message.timestamp, 1234);
    expect(message.mediaType, 'video');
    expect(message.mediaThumbnail, 'thumb');
    expect(message.deliveryStatus, 'entregado');
    expect(message.reactions, '❤️');
    expect(message.reactionByUid, {'uid-a': '😂', 'uid-b': '😂', 'uid-c': '👍'});
    expect(message.reactionSummary, '😂 2  👍');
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

  test('social directory users parse profile identity without exposing private users', () {
    final user = SocialUser.fromDirectory('cris', 'uid-4', {
      'uid': 'uid-4',
      'username': 'Cris',
      'usernameLower': 'cris',
      'displayName': 'Cristopher',
      'avatarUrl': 'https://example.test/avatar.jpg',
      'visibility': 'public',
    });

    expect(user.uid, 'uid-4');
    expect(user.username, 'Cris');
    expect(user.displayName, 'Cristopher');
    expect(user.avatarUrl, 'https://example.test/avatar.jpg');
    expect(user.visibility, 'public');
  });

  test('social user search matches username and display name, case-insensitively', () {
    const users = [
      SocialUser(
        uid: 'uid-1',
        username: 'cris',
        displayName: 'Cristopher',
        visibility: 'public',
      ),
      SocialUser(
        uid: 'uid-2',
        username: 'ana',
        displayName: 'Ana María',
        visibility: 'public',
      ),
      SocialUser(
        uid: 'uid-private',
        username: 'crisprivate',
        displayName: 'Cris Private',
        visibility: 'private',
      ),
    ];

    expect(filterSocialUsers(users, 'CRIS').map((user) => user.uid), ['uid-1']);
    expect(filterSocialUsers(users, 'maría').map((user) => user.uid), ['uid-2']);
    expect(filterSocialUsers(users, '   '), isEmpty);
    expect(filterSocialUsers(users, 'private'), isEmpty);
  });

  test('social username normalization accepts allowed format and rejects invalid names', () {
    expect(normalizeSocialUsername(' @Cris_2026 '), 'cris_2026');
    expect(() => normalizeSocialUsername('ab'), throwsArgumentError);
    expect(() => normalizeSocialUsername('Bad Name'), throwsArgumentError);
    expect(() => normalizeSocialUsername('this_username_is_way_too_long'), throwsArgumentError);
  });

}

