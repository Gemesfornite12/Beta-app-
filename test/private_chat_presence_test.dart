import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/private_chat_presence.dart';

void main() {
  group('PrivateChatPresence', () {
    test('parses online state and last-seen timestamp', () {
      final presence = PrivateChatPresence.fromMap({
        'online': true,
        'lastSeen': 1797681600000,
      });

      expect(presence.isOnline, isTrue);
      expect(presence.lastSeenMilliseconds, 1797681600000);
    });

    test('treats missing or malformed presence as offline', () {
      expect(PrivateChatPresence.fromMap(null).isOnline, isFalse);
      expect(
        PrivateChatPresence.fromMap({'online': 'yes'}).isOnline,
        isFalse,
      );
    });

    test('formats recent activity in seconds, minutes, and hours', () {
      final now = DateTime(2026, 12, 19, 12);
      expect(formatPrivateLastSeen(now.subtract(const Duration(seconds: 12)), now),
          'hace 12 segundos');
      expect(formatPrivateLastSeen(now.subtract(const Duration(minutes: 3)), now),
          'hace 3 minutos');
      expect(
        formatPrivateLastSeen(now.subtract(const Duration(hours: 2, minutes: 15)), now),
        'hace 2 horas y 15 minutos',
      );
    });

    test('formats activity older than 24 hours with duration and exact local date', () {
      final now = DateTime(2026, 12, 19, 12);
      final lastSeen = DateTime(2026, 12, 17, 8, 56);
      expect(
        formatPrivateLastSeen(lastSeen, now),
        'hace 2 días, 3 horas y 4 minutos · 17/12/2026 08:56',
      );
    });
  });

  group('PrivateChatTyping', () {
    test('shows typing only while the timestamp is fresh', () {
      final now = DateTime(2026, 12, 19, 12);
      final active = PrivateChatTyping.fromMap({
        'isTyping': true,
        'updatedAt': now.subtract(const Duration(seconds: 5)).millisecondsSinceEpoch,
      }, now: now);
      final expired = PrivateChatTyping.fromMap({
        'isTyping': true,
        'updatedAt': now.subtract(const Duration(seconds: 9)).millisecondsSinceEpoch,
      }, now: now);

      expect(active.isTyping, isTrue);
      expect(expired.isTyping, isFalse);
    });

    test('does not show typing when the remote value is false or malformed', () {
      final now = DateTime(2026, 12, 19, 12);
      expect(
        PrivateChatTyping.fromMap({'isTyping': false, 'updatedAt': now.millisecondsSinceEpoch}, now: now).isTyping,
        isFalse,
      );
      expect(PrivateChatTyping.fromMap(null, now: now).isTyping, isFalse);
    });
  });
}
