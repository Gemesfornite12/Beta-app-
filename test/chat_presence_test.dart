import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';

void main() {
  group('Chat typing and presence decoding', () {
    test('uses the Beta email key convention', () {
      expect(betaSafeChatEmailKey('cris.cook@example.com'), 'cris_cook@example.com');
    });

    test('typing names omit blanks, duplicates, and the current user', () {
      final names = decodeChatTypingNames(
        <Object?, Object?>{
          'a': 'Ana',
          'b': ' Cris ',
          'c': 'Ana',
          'd': '',
          'e': 42,
        },
        ownName: 'cris',
      );

      expect(names, ['Ana']);
    });

    test('presence omits self, malformed records, and entries older than two minutes', () {
      const now = 200000;
      final users = decodeChatPresence(
        <Object?, Object?>{
          'fresh': <Object?, Object?>{
            'email': 'ana@example.com',
            'name': 'Ana',
            'lastActive': now - 119999,
          },
          'self': <Object?, Object?>{
            'email': 'cris@example.com',
            'name': 'Cris',
            'lastActive': now - 10,
          },
          'stale': <Object?, Object?>{
            'email': 'old@example.com',
            'name': 'Old',
            'lastActive': now - 120000,
          },
          'future': <Object?, Object?>{
            'email': 'future@example.com',
            'name': 'Future',
            'lastActive': now + 1,
          },
          'malformed': <Object?, Object?>{
            'email': '',
            'name': 'Missing email',
            'lastActive': now,
          },
        },
        ownEmail: 'CRIS@example.com',
        nowMs: now,
      );

      expect(users.map((user) => user.name).toList(), ['Ana']);
    });
  });
}
