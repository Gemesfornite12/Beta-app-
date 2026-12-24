import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_presentation.dart';

void main() {
  group('Chat presentation helpers', () {
    test('labels today, yesterday and older dates consistently', () {
      final now = DateTime(2026, 12, 23, 12);
      expect(chatDayLabel(DateTime(2026, 12, 23, 8), now: now), 'HOY');
      expect(chatDayLabel(DateTime(2026, 12, 22, 8), now: now), 'AYER');
      expect(chatDayLabel(DateTime(2026, 12, 8), now: now), '08/12/2026');
    });

    test('formats local time with two digit fields', () {
      expect(chatTimeLabel(DateTime(2026, 12, 23, 6, 5)), '06:05');
    });

    test('creates safe initials for names and empty values', () {
      expect(chatInitials('Sahil Kumar'), 'SK');
      expect(chatInitials('sara'), 'S');
      expect(chatInitials('  '), '?');
    });
  });
}
