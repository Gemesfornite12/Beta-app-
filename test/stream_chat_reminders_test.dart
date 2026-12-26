import 'package:flutter_test/flutter_test.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'package:omnistudio_flutter_prototype/chat/stream_chat_reminders.dart';

void main() {
  test('saved message preview prefers text and labels bookmarks', () {
    final reminder = MessageReminder(
      channelCid: 'messaging:general',
      messageId: 'message-1',
      userId: 'user-1',
      message: Message(text: '  Revisar el documento  '),
    );

    expect(streamReminderPreview(reminder), 'Revisar el documento');
    expect(streamReminderKind(reminder), 'Guardado para después');
  });

  test('scheduled reminder is distinguished from a bookmark', () {
    final reminder = MessageReminder(
      channelCid: 'messaging:general',
      messageId: 'message-2',
      userId: 'user-1',
      remindAt: DateTime.utc(2026, 12, 27),
    );

    expect(streamReminderPreview(reminder), 'Mensaje guardado');
    expect(streamReminderKind(reminder), 'Recordatorio programado');
  });
}
