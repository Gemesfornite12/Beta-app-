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
  final _updates = StreamController<void>.broadcast(sync: true);
  final List<String> loadedUids = [];
  final List<String> loadedChannels = [];
  final List<({String uid, String channelId, String beforeMessageId})> olderPageRequests = [];
  final List<String> watchedChannels = [];
  final List<({String uid, String channelId, bool isTyping})> typingWrites = [];
  final List<({String uid, String channelId})> presenceUpdates = [];
  final List<({String uid, String channelId, String text})> sentTexts = [];
  final List<({String uid, String channelId, String messageId, String emoji})> reactionWrites = [];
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
  final List<({String uid, String channelId, String filePath, String mimeType, int durationMs, List<double> waveform})> sentVoiceNotes = [];

  List<ChatMessage> _forChannel(String channelId) => messages
      .where((message) => message.channelId == channelId)
      .toList()
    ..sort(compareChatMessages);

  List<ChatMessage> _latestForChannel(String channelId) {
    final all = _forChannel(channelId);
    final start = all.length > chatMessagePageSize
        ? all.length - chatMessagePageSize
        : 0;
    return all.sublist(start);
  }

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
    return _latestForChannel(channelId);
  }

  @override
  Future<ChatMessagePage> loadOlderMessages({
    required String uid,
    required String channelId,
    required ChatMessage before,
  }) async {
    loadedUids.add(uid);
    loadedChannels.add(channelId);
    olderPageRequests.add((
      uid: uid,
      channelId: channelId,
      beforeMessageId: before.databaseKey.isNotEmpty ? before.databaseKey : before.id,
    ));
    final older = _forChannel(channelId)
        .where((message) => compareChatMessages(message, before) < 0)
        .toList();
    final hasMore = older.length > chatMessagePageSize;
    final start = hasMore ? older.length - chatMessagePageSize : 0;
    return ChatMessagePage(
      messages: older.sublist(start),
      hasMore: hasMore,
    );
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String uid, String channelId) async* {
    loadedUids.add(uid);
    watchedChannels.add(channelId);
    yield _latestForChannel(channelId);
    yield* _updates.stream.map((_) => _latestForChannel(channelId));
  }

  @override
  Stream<List<String>> watchTyping(String uid, String channelId) =>
      Stream<List<String>>.value(const []);

  @override
  Future<void> setTyping(String uid, String channelId, bool isTyping) async {
    typingWrites.add((uid: uid, channelId: channelId, isTyping: isTyping));
  }

  @override
  Stream<List<ChatPresence>> watchPresence(String uid, String channelId) =>
      Stream<List<ChatPresence>>.value(const []);

  @override
  Future<void> updatePresence(String uid, String channelId) async {
    presenceUpdates.add((uid: uid, channelId: channelId));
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
  Future<void> sendVoiceNote({
    required String uid,
    required String channelId,
    required String filePath,
    required String mimeType,
    required int durationMs,
    required List<double> waveform,
  }) async {
    sentVoiceNotes.add((uid: uid, channelId: channelId, filePath: filePath, mimeType: mimeType, durationMs: durationMs, waveform: List<double>.of(waveform)));
    await attachmentGate;
    if (voiceNoteError != null) throw voiceNoteError!;
  }

  @override
  Future<void> toggleReaction({
    required String uid,
    required String channelId,
    required String messageId,
    required String emoji,
  }) async {
    reactionWrites.add((uid: uid, channelId: channelId, messageId: messageId, emoji: emoji));
    if (reactionError != null) throw reactionError!;
    final index = messages.indexWhere((item) => item.id == messageId);
    if (index < 0) throw StateError('Message not found');
    final message = messages[index];
    messages[index] = ChatMessage(
      id: message.id,
      channelId: message.channelId,
      senderName: message.senderName,
      senderEmail: message.senderEmail,
      senderId: message.senderId,
      databaseKey: message.databaseKey,
      databaseSource: message.databaseSource,
      text: message.text,
      timestamp: message.timestamp,
      mediaType: message.mediaType,
      mediaUrl: message.mediaUrl,
      mediaThumbnail: message.mediaThumbnail,
      deliveryStatus: message.deliveryStatus,
      reactions: toggleBetaReaction(message.reactions, emoji),
      audioDurationMs: message.audioDurationMs,
      audioWaveform: message.audioWaveform,
    );
    _updates.add(null);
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
    Set<String>? initiallyLikedPostKeys,
    this.publishError,
    this.publishGate,
    this.likeError,
    this.likeGate,
  })  : posts = List<SocialPost>.of(posts ?? const []),
        likedPostKeys = Set<String>.of(initiallyLikedPostKeys ?? const {});

  final List<SocialPost> posts;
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

