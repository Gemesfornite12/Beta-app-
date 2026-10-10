import 'dart:async';

import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/social/social_repository.dart';

class FakeChatRepository implements ChatRepository {
  FakeChatRepository({
    List<ChatChannel>? channels,
    List<ChatMessage>? messages,
    this.sendError,
  })  : channels = channels ?? const [],
        messages = List<ChatMessage>.of(messages ?? const []);

  final List<ChatChannel> channels;
  final List<ChatMessage> messages;
  final Object? sendError;
  final _updates = StreamController<void>.broadcast(sync: true);
  final List<String> loadedUids = [];
  final List<String> loadedChannels = [];
  final List<String> watchedChannels = [];
  final List<({String uid, String channelId, String text})> sentTexts = [];

  List<ChatMessage> _forChannel(String channelId) => messages
      .where((message) => message.channelId == channelId)
      .toList(growable: false);

  void publishMessage(ChatMessage message) {
    messages.add(message);
    _updates.add(null);
  }

  Future<void> dispose() => _updates.close();

  @override
  Future<List<ChatChannel>> loadChannels(String uid) async {
    loadedUids.add(uid);
    return channels;
  }

  @override
  Future<List<ChatMessage>> loadMessages(String uid, String channelId) async {
    loadedUids.add(uid);
    loadedChannels.add(channelId);
    return _forChannel(channelId);
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String uid, String channelId) async* {
    loadedUids.add(uid);
    watchedChannels.add(channelId);
    yield _forChannel(channelId);
    yield* _updates.stream.map((_) => _forChannel(channelId));
  }

  @override
  Future<void> sendText(String uid, String channelId, String text) async {
    sentTexts.add((uid: uid, channelId: channelId, text: text));
    if (sendError != null) throw sendError!;
    publishMessage(ChatMessage(
      id: 'fake-${sentTexts.length}',
      channelId: channelId,
      senderName: 'Test User',
      senderEmail: 'test@example.test',
      text: text,
      timestamp: sentTexts.length,
    ));
  }
}

class FakeSocialRepository implements SocialRepository {
  FakeSocialRepository({
    List<SocialPost>? posts,
    this.publishError,
    this.publishGate,
  }) : posts = List<SocialPost>.of(posts ?? const []);

  final List<SocialPost> posts;
  final Object? publishError;
  final Future<void>? publishGate;
  final List<String> loadedUids = [];
  final List<({String uid, String caption})> publishedTexts = [];

  @override
  Future<List<SocialPost>> loadFeed(String uid) async {
    loadedUids.add(uid);
    return List<SocialPost>.of(posts);
  }

  @override
  Future<SocialPost> publishText(String uid, String caption) async {
    publishedTexts.add((uid: uid, caption: caption));
    await publishGate;
    if (publishError != null) throw publishError!;
    final post = SocialPost(
      id: 'fake-social-${publishedTexts.length}',
      ownerUid: uid,
      username: 'test-user',
      displayName: 'Test User',
      caption: caption,
      createdAt: publishedTexts.length,
    );
    posts.add(post);
    return post;
  }
}
