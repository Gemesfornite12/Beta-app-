import 'chat_repository.dart';

enum ChatChannelFilter { all, normal, private, groups }

List<ChatChannel> filterChatChannels(
  List<ChatChannel> channels,
  ChatChannelFilter filter,
) {
  return channels.where((channel) {
    switch (filter) {
      case ChatChannelFilter.all:
        return true;
      case ChatChannelFilter.normal:
        return !channel.isDirect && !channel.isGroup;
      case ChatChannelFilter.private:
        return channel.isDirect && !channel.isGroup;
      case ChatChannelFilter.groups:
        return channel.isGroup;
    }
  }).toList(growable: false);
}
