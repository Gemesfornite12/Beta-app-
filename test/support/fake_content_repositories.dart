import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/social/social_repository.dart';

class FakeChatRepository implements ChatRepository {
  FakeChatRepository({List<ChatChannel>? channels, List<ChatMessage>? messages})
      : channels = channels ?? const [],
        messages = messages ?? const [];

  final List<ChatChannel> channels;
  final List<ChatMessage> messages;
  final List<String> loadedUids = [];
  final List<String> loadedChannels = [];

  @override
  Future<List<ChatChannel>> loadChannels(String uid) async {
    loadedUids.add(uid);
    return channels;
  }

  @override
  Future<List<ChatMessage>> loadMessages(String uid, String channelId) async {
    loadedUids.add(uid);
    loadedChannels.add(channelId);
    return messages.where((message) => message.channelId == channelId).toList();
  }
}

class FakeSocialRepository implements SocialRepository {
  FakeSocialRepository({List<SocialPost>? posts}) : posts = posts ?? const [];

  final List<SocialPost> posts;
  final List<String> loadedUids = [];

  @override
  Future<List<SocialPost>> loadFeed(String uid) async {
    loadedUids.add(uid);
    return posts;
  }
}
