import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/group_chat.dart';

void main() {
  test('presence parser accepts online and offline states with numeric lastSeen', () {
    expect(ChatPresence.fromMap({'online': false, 'lastSeen': 1700}).online, isFalse);
    expect(ChatPresence.fromMap({'online': true, 'lastSeen': 1800}).lastSeen, 1800);
  });
}
