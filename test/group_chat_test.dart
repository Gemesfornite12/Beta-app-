import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/group_chat.dart';

void main() {
  group('Group chat validation and payloads', () {
    test('validates group names and rejects empty or oversized values', () {
      expect(validateGroupName('  Equipo  '), 'Equipo');
      expect(() => validateGroupName(' '), throwsArgumentError);
      expect(() => validateGroupName(List.filled(81, 'x').join()), throwsArgumentError);
    });
    test('requires another non-empty UID for invitations', () {
      expect(validateGroupInvitee('user-a', ' user-b '), 'user-b');
      expect(() => validateGroupInvitee('user-a', 'user-a'), throwsArgumentError);
      expect(() => validateGroupInvitee('user-a', ' '), throwsArgumentError);
    });
    test('creates metadata with creator as member and admin', () {
      expect(groupMetaPayload(groupId:'g1', name:'Grupo', creatorUid:'a', timestamp:10), {
        'groupId':'g1','name':'Grupo','creatorUid':'a','admins':{'a':true},
        'members':{'a':true},'createdAt':10,'updatedAt':10,
      });
    });
    test('stores independent delegated group permissions', () {
      const permissions = GroupMemberPermissions(addUsers: true, removeMembers: false, managePermissions: true);
      expect(permissions.toMap(), {'addUsers': true, 'removeMembers': false, 'managePermissions': true});
      expect(GroupMemberPermissions.fromValue({'addUsers': true, 'removeMembers': true}),
          const GroupMemberPermissions(addUsers: true, removeMembers: true));
    });
    test('builds pending invitation without changing the inviter identity', () {
      expect(groupInvitationPayload(groupId:'g1', inviterUid:'a', inviteeUid:'b', timestamp:10), {
        'groupId':'g1','inviterUid':'a','inviteeUid':'b','status':'pending','createdAt':10,'updatedAt':10,
      });
    });
    test('validates and trims group messages', () {
      expect(groupMessagePayload(senderUid:'a', text:' Hola ', timestamp:20),
          {'senderUid':'a','text':'Hola','timestamp':20});
      expect(() => groupMessagePayload(senderUid:'a', text:' ', timestamp:20), throwsArgumentError);
      expect(() => groupMessagePayload(senderUid:'a', text:List.filled(4001,'x').join(), timestamp:20), throwsArgumentError);
    });

    test('parses attachment-only group messages and preserves media metadata', () {
      final message = GroupChatMessage.fromMap('voice-1', {
        'senderUid': 'user-a',
        'text': '',
        'timestamp': 700,
        'mediaType': 'audio',
        'mediaUrl': 'https://media.example/voice.ogg',
        'mediaThumbnail': null,
        'fileName': 'voice-note.ogg',
        'audioDurationMs': 4200,
        'audioWaveform': [0.1, 0.4, 0.8],
        'reactions': '👍 1',
        'reactionByUid': {'user-b': '👍'},
      });
      expect(message.text, isEmpty);
      expect(message.mediaType, 'audio');
      expect(message.mediaUrl, 'https://media.example/voice.ogg');
      expect(message.fileName, 'voice-note.ogg');
      expect(message.audioDurationMs, 4200);
      expect(message.audioWaveform, [0.1, 0.4, 0.8]);
      expect(message.reactions, '👍 1');
      expect(message.reactionByUid, {'user-b': '👍'});
    });

    test('requires confirmed group membership and returns only active members', () {
      expect(groupChatMemberUids({'user-a': true, 'user-b': true, 'user-c': false}, 'user-a'),
          ['user-a', 'user-b']);
      expect(() => groupChatMemberUids({'user-b': true}, 'user-a'), throwsStateError);
      expect(() => groupChatMemberUids(null, 'user-a'), throwsStateError);
    });

    test('parses presence without accepting malformed values', () {
      expect(ChatPresence.fromMap({'online':true,'lastSeen':123}).online, isTrue);
      expect(() => ChatPresence.fromMap({'online':'yes','lastSeen':123}), throwsFormatException);
    });
  });
}
