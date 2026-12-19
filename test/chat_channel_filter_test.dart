import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_channel_filter.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';

void main() {
  const channels = [
    ChatChannel(id: 'normal', name: 'Ana'),
    ChatChannel(id: 'direct', name: 'Luis', isDirect: true),
    ChatChannel(id: 'group', name: 'Equipo', isGroup: true),
  ];

  test('all filter keeps every conversation type', () {
    expect(filterChatChannels(channels, ChatChannelFilter.all).map((c) => c.id),
        ['normal', 'direct', 'group']);
  });

  test('normal filter excludes direct and group conversations', () {
    expect(filterChatChannels(channels, ChatChannelFilter.normal).map((c) => c.id),
        ['normal']);
  });

  test('private filter includes only direct conversations', () {
    expect(filterChatChannels(channels, ChatChannelFilter.private).map((c) => c.id),
        ['direct']);
  });

  test('groups filter includes only group conversations', () {
    expect(filterChatChannels(channels, ChatChannelFilter.groups).map((c) => c.id),
        ['group']);
  });
}
