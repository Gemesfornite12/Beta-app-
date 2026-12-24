import 'dart:async';

import 'package:omnistudio_flutter_prototype/chat/chat_repository.dart';
import 'package:omnistudio_flutter_prototype/social/social_repository.dart';

class FakeChatRepository implements ChatRepository {
  FakeChatRepository({
    List<ChatChannel>? channels,
    List<ChatMessage>? messages,
    this.sendError,
    this.attachmentError,
    this.attachmentGate,
    this.voiceNoteError,
    this.reactionError,
  })  : channels = channels ?? const [],
        messages = List<ChatMessage>.of(messages ?? const []);

  final List<ChatChannel> channels;
  final List<ChatMessage> messages;
  final Object? sendError;
  final Object? attachmentError;
  final Future<void>? attachmentGate;
  final Object? voiceNoteError;
  final Object? reactionError;
  final List<({String uid, String channelId, String filePath, String mimeType, int durationMs, List<double> waveform})> sentVoiceNotes = [];
  final List<({String uid, String channelId, String messageId, String reaction})> reactionWrites = [];
  final Map<String, Map<String, String>> reactionsByMessageAndUid = {};
  final _updates = StreamController<void>.broadcast(sync: true);
  final List<String> loadedUids = [];
  final List<String> loadedChannels = [];
  final List<String> watchedChannels = [];
  final List<({String uid, String channelId, String text})> sentTexts = [];
  final List<({
    String uid,
    String channelId,
    String filePath,
    String fileName,
    String mimeType,
    String mediaType,
    String? thumbnailPath,
    String caption,
  })> sentAttachments = [];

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

  @override
  Future<void> setReaction({
    required String uid,
    required String channelId,
    required String messageId,
    required String reaction,
  }) async {
    reactionWrites.add((uid: uid, channelId: channelId, messageId: messageId, reaction: reaction));
    if (reactionError != null) throw reactionError!;
    final index = messages.indexWhere((item) => item.id == messageId && item.channelId == channelId);
    if (index < 0) throw StateError('Message not found');
    final perUser = reactionsByMessageAndUid.putIfAbsent('$channelId/$messageId', () => {});
    if (reaction.isEmpty) {
      perUser.remove(uid);
    } else {
      perUser[uid] = reaction;
    }
    final message = messages[index];
    messages[index] = ChatMessage(
      id: message.id, channelId: message.channelId, senderName: message.senderName,
      senderEmail: message.senderEmail, text: message.text, timestamp: message.timestamp,
      mediaType: message.mediaType, mediaUrl: message.mediaUrl,
      mediaThumbnail: message.mediaThumbnail, deliveryStatus: message.deliveryStatus,
      reactions: message.reactions,
      reactionByUid: Map<String, String>.of(perUser),
      audioDurationMs: message.audioDurationMs,
      audioWaveform: message.audioWaveform,
    );
    _updates.add(null);
  }

  @override
  Future<void> sendVoiceNote({required String uid, required String channelId, required String filePath, required String mimeType, required int durationMs, required List<double> waveform}) async {
    sentVoiceNotes.add((uid: uid, channelId: channelId, filePath: filePath, mimeType: mimeType, durationMs: durationMs, waveform: List<double>.of(waveform)));
    await attachmentGate;
    if (voiceNoteError != null) throw voiceNoteError!;
  }

  @override
  Future<void> sendAttachment({
    required String uid,
    required String channelId,
    required String filePath,
    required String fileName,
    required String mimeType,
    required String mediaType,
    required String? thumbnailPath,
    required String caption,
  }) async {
    sentAttachments.add((
      uid: uid,
      channelId: channelId,
      filePath: filePath,
      fileName: fileName,
      mimeType: mimeType,
      mediaType: mediaType,
      thumbnailPath: thumbnailPath,
      caption: caption,
    ));
    await attachmentGate;
    if (attachmentError != null) throw attachmentError!;
  }
}

class FakeSocialRepository implements SocialRepository {
  FakeSocialRepository({
    List<SocialPost>? posts,
    List<SocialUser>? users,
    Set<String>? initiallyLikedPostKeys,
    this.publishError,
    this.publishGate,
    this.likeError,
    this.likeGate,
  })  : posts = List<SocialPost>.of(posts ?? const []),
        users = List<SocialUser>.of(users ?? const []),
        likedPostKeys = Set<String>.of(initiallyLikedPostKeys ?? const {});

  String username = 'test-user';
  bool profileIsPublic = false;
  final List<({String uid, bool isPublic})> visibilityWrites = [];
  final List<SocialPost> posts;
  final List<SocialUser> users;
  final Object? publishError;
  final Future<void>? publishGate;
  final Object? likeError;
  final Future<void>? likeGate;
  final List<String> loadedUids = [];
  final List<({String uid, String caption})> publishedTexts = [];
  final Set<String> likedPostKeys;
  final List<({String uid, String ownerUid, String postId})> likedReads = [];
  final List<({String uid, String ownerUid, String postId, bool liked})> likeWrites = [];

  String _postKey(SocialPost post) => '${post.ownerUid}:${post.id}';

  final List<String> ensuredProfileUids = [];

  @override
  Future<void> ensureMyProfile(String uid) async {
    ensuredProfileUids.add(uid);
  }

  @override
  Future<List<SocialUser>> searchUsers(String uid, String query) async =>
      filterSocialUsers(users, query);

  @override
  Future<String> loadMyUsername(String uid) async => username;

  @override
  Future<void> updateMyUsername(String uid, String next) async {
    username = normalizeSocialUsername(next);
  }

  @override
  Future<bool> loadMyProfileIsPublic(String uid) async => profileIsPublic;

  @override
  Future<void> setMyProfileVisibility(String uid, {required bool isPublic}) async {
    visibilityWrites.add((uid: uid, isPublic: isPublic));
    profileIsPublic = isPublic;
  }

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

  @override
  Future<bool> isLiked(String uid, SocialPost post) async {
    likedReads.add((uid: uid, ownerUid: post.ownerUid, postId: post.id));
    return likedPostKeys.contains(_postKey(post));
  }

  @override
  Future<void> setLiked(String uid, SocialPost post, bool liked) async {
    likeWrites.add((
      uid: uid,
      ownerUid: post.ownerUid,
      postId: post.id,
      liked: liked,
    ));
    await likeGate;
    if (likeError != null) throw likeError!;
    if (liked) {
      likedPostKeys.add(_postKey(post));
    } else {
      likedPostKeys.remove(_postKey(post));
    }
  }
}


