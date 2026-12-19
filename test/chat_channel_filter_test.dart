import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_channel_filter.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';

void main() {
  const channels = [
    ChatChannel(id: 'normal', name: 'Canal'),
    ChatChannel(id: 'direct', name: 'Luis', isDirect: true),
    ChatChannel(id: 'group', name: 'Equipo', isGroup: true),
  ];

  test('all filter keeps every legacy conversation', () {
    expect(filterChatChannels(channels, ChatChannelFilter.all).map((c) => c.id),
        ['normal', 'direct', 'group']);
  });

  test('normal filter includes standard one-to-one and non-group channels', () {
    expect(filterChatChannels(channels, ChatChannelFilter.normal).map((c) => c.id),
        ['normal', 'direct']);
  });

  test('private filter does not misclassify legacy direct chats as secure private chats', () {
    expect(filterChatChannels(channels, ChatChannelFilter.private), isEmpty);
  });

  test('groups filter includes only group conversations', () {
    expect(filterChatChannels(channels, ChatChannelFilter.groups).map((c) => c.id),
        ['group']);
  });
}
