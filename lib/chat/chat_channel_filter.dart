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
        // Legacy direct channels are ordinary one-to-one chats, not secure
        // request-gated conversations. Keep all non-group legacy channels.
        return !channel.isGroup;
      case ChatChannelFilter.private:
        // Secure private conversations live under privateChats/{id}; they
        // are not legacy ChatChannel records and must not be inferred from
        // isDirect. A dedicated authorized conversation index is still needed.
        return false;
      case ChatChannelFilter.groups:
        return channel.isGroup;
    }
  }).toList(growable: false);
}
