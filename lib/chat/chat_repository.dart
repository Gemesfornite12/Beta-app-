import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'chat_media_upload.dart';
import 'chat_message_schema.dart';

const omniRealtimeDatabaseUrl =
    'https://omnistudio-caaf5-default-rtdb.firebaseio.com';

class ChatGroupMember {
  const ChatGroupMember({
    this.uid = '',
    required this.email,
    required this.name,
    this.role = 'member',
    this.canSendMessages = true,
    this.canSendMedia = true,
    this.canInviteMembers = true,
    this.avatarUrl = '',
  });

  /// Empty for legacy or unverified member records; never infer from email.
  final String uid;
  final String email;
  final String name;
  final String role;
  final bool canSendMessages;
  final bool canSendMedia;
  final bool canInviteMembers;
  final String avatarUrl;

  factory ChatGroupMember.fromMap(Map<Object?, Object?> map) => ChatGroupMember(
        uid: _string(map['uid']),
        email: _string(map['email']),
        name: _string(map['name']),
        role: _string(map['role']).isEmpty ? 'member' : _string(map['role']),
        canSendMessages: map['canSendMessages'] != false,
        canSendMedia: map['canSendMedia'] != false,
        canInviteMembers: map['canInviteMembers'] != false,
        avatarUrl: _string(map['avatarUrl']),
      );

  Map<String, Object?> toDatabaseMap() => {
        if (uid.trim().isNotEmpty) 'uid': uid.trim(),
        'email': email,
        'name': name,
        'role': role,
        'canSendMessages': canSendMessages,
        'canSendMedia': canSendMedia,
        'canInviteMembers': canInviteMembers,
        'avatarUrl': avatarUrl,
      };
}

class ChatChannel {
  const ChatChannel({
    required this.id,
    required this.name,
    this.description = '',
    this.iconEmoji = '💬',
    this.isDirect = false,
    this.isGroup = false,
    this.lastMessage = '',
    this.lastMessageTimestamp = 0,
    this.lastMessageMediaType = '',
    this.lastMessageMediaUrl,
    this.lastMessageMediaThumbnail,
    this.creatorEmail = '',
    this.creatorUid = '',
    this.members = const [],
  });

  final String id;
  final String name;
  final String description;
  final String iconEmoji;
  final bool isDirect;
  final bool isGroup;
  final String lastMessage;
  final int lastMessageTimestamp;
  final String lastMessageMediaType;
  final String? lastMessageMediaUrl;
  final String? lastMessageMediaThumbnail;
  String? get lastMessagePreviewUrl => lastMessageMediaType == 'video'
      ? lastMessageMediaThumbnail
      : (lastMessageMediaType == 'image' || lastMessageMediaType == 'gif')
          ? lastMessageMediaUrl
          : null;
  final String creatorEmail;
  /// Stable Firebase Auth UID for new channels; blank on legacy records.
  final String creatorUid;
  final List<ChatGroupMember> members;

  factory ChatChannel.fromMap(String key, Map<Object?, Object?> map) =>
      ChatChannel.fromData(key, map);

  bool includesEmail(String email) {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return false;
    return members.any((member) =>
            member.email.trim().toLowerCase() == normalizedEmail) ||
        creatorEmail.trim().toLowerCase() == normalizedEmail;
  }

  /// Stable identity fields are persisted only when supplied by authenticated or
  /// trusted typed input; legacy members are never assigned UIDs from email.
  Map<String, Object?> toDatabaseMap() => {
        'id': id,
        'name': name,
        'description': description,
        'iconEmoji': iconEmoji,
        'isDirect': isDirect,
        'isGroup': isGroup,
        'creatorEmail': creatorEmail,
        if (creatorUid.trim().isNotEmpty) 'creatorUid': creatorUid.trim(),
        'members': members.map((member) => member.toDatabaseMap()).toList(),
      };

  static ChatChannel fromData(String key, Map<Object?, Object?> map) {
    final latest = _latestMessageMap(map['messages']);
    final storedPreview = _string(map['lastMessageText']).isNotEmpty
        ? _string(map['lastMessageText'])
        : _string(map['lastMessage']);
    final latestTimestamp = _integer(map['lastMessageTimestamp']);
    final rawMembers = map['members'];
    final members = rawMembers is List
        ? rawMembers
            .whereType<Map>()
            .map((member) => ChatGroupMember.fromMap(
                  Map<Object?, Object?>.from(member),
                ))
            .toList()
        : const <ChatGroupMember>[];
    return ChatChannel(
      id: _string(map['id']).isEmpty ? key : _string(map['id']),
      name: _string(map['name']),
      description: _string(map['description']),
      iconEmoji: _string(map['iconEmoji']).isEmpty
          ? '💬'
          : _string(map['iconEmoji']),
      isDirect: map['isDirect'] == true,
      isGroup: map['isGroup'] == true,
      lastMessage: storedPreview.isNotEmpty
          ? storedPreview
          : _string(latest?['text']),
      lastMessageTimestamp: latestTimestamp > 0
          ? latestTimestamp
          : _integer(latest?['timestamp']),
      lastMessageMediaType: _string(latest?['mediaType']),
      lastMessageMediaUrl: _nullableString(latest?['mediaUrl']),
      lastMessageMediaThumbnail: _nullableString(latest?['mediaThumbnail']),
      creatorEmail: _string(map['creatorEmail']),
      creatorUid: _string(map['creatorUid']),
      members: members,
    );
  }
}

const int chatMessagePageSize = 50;

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.channelId,
    required this.senderName,
    required this.senderEmail,
    this.senderId = '',
    this.databaseKey = '',
    this.databaseSource = 'rtdb',
    required this.text,
    required this.timestamp,
    this.mediaType = '',
    this.mediaUrl,
    this.mediaThumbnail,
    this.deliveryStatus = 'enviado',
    this.sentTimestamp = 0,
    this.deliveredTimestamp = 0,
    this.seenTimestamp = 0,
    this.seenBy = '',
    this.reactions = '',
    this.audioDurationMs = 0,
    this.audioWaveform = const [],
  });

  final String id;
  final String channelId;
  final String senderName;
  final String senderEmail;
  /// Empty only for legacy records written before sender UID serialization.
  final String senderId;
  /// Storage key used as the RTDB/Firestore pagination cursor.
  final String databaseKey;
  /// Internal read source; never serialized to either backend.
  final String databaseSource;
  final String text;
  final int timestamp;
  final String mediaType;
  final String? mediaUrl;
  final String? mediaThumbnail;
  final String deliveryStatus;
  final int sentTimestamp;
  final int deliveredTimestamp;
  final int seenTimestamp;
  final String seenBy;
  final String reactions;
  final int audioDurationMs;
  final List<double> audioWaveform;

  factory ChatMessage.fromMap(
    String key,
    String channelId,
    Map<Object?, Object?> map, {
    String databaseSource = 'rtdb',
  }) => ChatMessage(
        id: _string(map['firestoreId']).isEmpty
            ? key
            : _string(map['firestoreId']),
        databaseKey: key,
        databaseSource: databaseSource,
        channelId: _string(map['channelId']).isEmpty
            ? channelId
            : _string(map['channelId']),
        senderName: _string(map['senderName']).isEmpty
            ? 'Usuario'
            : _string(map['senderName']),
        senderEmail: _string(map['senderEmail']),
        senderId: _string(map['senderId']),
        text: _string(map['text']),
        timestamp: _integer(map['timestamp']),
        mediaType: _string(map['mediaType']),
        mediaUrl: _nullableString(map['mediaUrl']),
        mediaThumbnail: _nullableString(map['mediaThumbnail']),
        deliveryStatus: _string(map['deliveryStatus']).isEmpty
            ? 'enviado'
            : _string(map['deliveryStatus']),
        sentTimestamp: _integer(map['sentTimestamp']) > 0
            ? _integer(map['sentTimestamp'])
            : _integer(map['timestamp']),
        deliveredTimestamp: _integer(map['deliveredTimestamp']),
        seenTimestamp: _integer(map['seenTimestamp']),
        seenBy: _string(map['seenBy']),
        reactions: _string(map['reactions']),
        audioDurationMs: _integer(map['audioDurationMs']),
        audioWaveform: _asDoubleList(map['audioWaveform']),
      );
}

class ChatMessagePage {
  const ChatMessagePage({required this.messages, required this.hasMore});

  /// Messages in chronological order.
  final List<ChatMessage> messages;
  final bool hasMore;
}

String chatMessageCursorKey(ChatMessage message) =>
    message.databaseKey.isNotEmpty ? message.databaseKey : message.id;

int compareChatMessages(ChatMessage left, ChatMessage right) {
  final byTimestamp = left.timestamp.compareTo(right.timestamp);
  return byTimestamp != 0
      ? byTimestamp
      : chatMessageCursorKey(left).compareTo(chatMessageCursorKey(right));
}

class ChatPresence {
  const ChatPresence({
    required this.email,
    required this.name,
    required this.lastActive,
  });

  final String email;
  final String name;
  final int lastActive;
}

String betaSafeChatEmailKey(String email) => email.replaceAll('.', '_');

List<String> decodeChatTypingNames(Object? value, {required String ownName}) {
  if (value is! Map) return const [];
  final own = ownName.trim().toLowerCase();
  return value.values
      .whereType<String>()
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty && name.toLowerCase() != own)
      .toSet()
      .toList(growable: false);
}

List<ChatPresence> decodeChatPresence(
  Object? value, {
  required String ownEmail,
  required int nowMs,
  int freshnessMs = 120000,
}) {
  if (value is! Map) return const [];
  final own = ownEmail.trim().toLowerCase();
  final users = <ChatPresence>[];
  for (final item in value.values) {
    if (item is! Map) continue;
    final entry = Map<Object?, Object?>.from(item);
    final email = _string(entry['email']).trim();
    final name = _string(entry['name']).trim();
    final lastActive = _integer(entry['lastActive']);
    final age = nowMs - lastActive;
    if (email.isEmpty || name.isEmpty || lastActive <= 0 || age < 0 || age >= freshnessMs) {
      continue;
    }
    if (own.isNotEmpty && email.toLowerCase() == own) continue;
    users.add(ChatPresence(email: email, name: name, lastActive: lastActive));
  }
  return users;
}

const allowedChatReactionEmojis = <String>{'👍', '❤️', '😂', '😮', '😢', '🙏'};

/// Matches Beta's comma-separated `reactions` RTDB field and toggle behavior.
String toggleBetaReaction(String current, String emoji) {
  if (!allowedChatReactionEmojis.contains(emoji)) {
    throw ArgumentError.value(emoji, 'emoji', 'Reacción no admitida.');
  }
  final values = current.split(',').where((value) => value.isNotEmpty).toList();
  if (values.contains(emoji)) {
    values.remove(emoji);
  } else {
    values.add(emoji);
  }
  return values.join(',');
}

abstract interface class ChatRepository {
  Future<List<ChatChannel>> loadChannels(String uid);
  Future<List<ChatMessage>> loadMessages(String uid, String channelId);
  Future<ChatMessagePage> loadOlderMessages({
    required String uid,
    required String channelId,
    required ChatMessage before,
  });
  Stream<List<ChatMessage>> watchMessages(String uid, String channelId);
  Stream<List<String>> watchTyping(String uid, String channelId);
  Future<void> setTyping(String uid, String channelId, bool isTyping);
  Stream<List<ChatPresence>> watchPresence(String uid, String channelId);
  Future<void> updatePresence(String uid, String channelId);
  Future<void> sendText(String uid, String channelId, String text);
  Future<void> sendVoiceNote({
    required String uid,
    required String channelId,
    required String filePath,
    required String mimeType,
    required int durationMs,
    required List<double> waveform,
  });
  Future<void> toggleReaction({
    required String uid,
    required String channelId,
    required String messageId,
    required String emoji,
  });
  Future<void> sendAttachment({
    required String uid,
    required String channelId,
    required String filePath,
    required String fileName,
    required String mimeType,
    required String mediaType,
    required String? thumbnailPath,
    required String caption,
  });
}

/// RTDB is the primary chat store, matching Beta's
/// `chats/{channelId}/messages/{messageId}` schema. Firestore remains a
/// read-only compatibility fallback; new messages are written only to RTDB.
class FirebaseChatRepository implements ChatRepository {
  FirebaseChatRepository({
    FirebaseAuth? auth,
    FirebaseDatabase? realtimeDatabase,
    FirebaseFirestore? firestore,
    ChatMediaUploadGateway? mediaUploadGateway,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _realtimeDatabase = realtimeDatabase ??
            FirebaseDatabase.instanceFor(
              app: FirebaseAuth.instance.app,
              databaseURL: omniRealtimeDatabaseUrl,
            ),
        _firestore = firestore ?? FirebaseFirestore.instance,
        _mediaUploadGateway = mediaUploadGateway ??
            FirebaseChatMediaUploadGateway(auth: auth ?? FirebaseAuth.instance);

  final FirebaseAuth _auth;
  final FirebaseDatabase _realtimeDatabase;
  final FirebaseFirestore _firestore;
  final ChatMediaUploadGateway _mediaUploadGateway;

  /// Writes a new RTDB group with authenticated creator identity. Member UIDs
  /// are preserved only when explicitly provided; email is display data only.
  Future<ChatChannel> createGroupChannel({
    required String uid,
    required String name,
    String description = '',
    String iconEmoji = '👥',
    List<ChatGroupMember> members = const [],
  }) async {
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) {
      throw StateError('La cuenta autenticada no tiene un correo disponible.');
    }
    final groupRef = _realtimeDatabase.ref('chats').push();
    final groupId = groupRef.key;
    if (groupId == null) {
      throw StateError('Firebase no pudo generar el identificador del grupo.');
    }
    final owner = ChatGroupMember(
      uid: user.uid,
      email: email,
      name: user.displayName?.trim().isNotEmpty == true
          ? user.displayName!.trim()
          : email.split('@').first,
      role: 'owner',
    );
    final group = ChatChannel(
      id: groupId,
      name: name.trim(),
      description: description,
      iconEmoji: iconEmoji,
      isGroup: true,
      creatorEmail: email,
      creatorUid: user.uid,
      members: [owner, ...members.where((member) => member.uid != user.uid)],
    );
    await groupRef.set(group.toDatabaseMap());
    return group;
  }

  User _requireUserForUid(String uid) {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('La sesión cambió; vuelve a abrir Chat.');
    }
    return user;
  }

  Future<void> _updateChannelPreview({
    required String uid,
    required String channelId,
    required String text,
    required int timestamp,
    required String senderName,
  }) {
    _requireUserForUid(uid);
    return _realtimeDatabase.ref('chats/$channelId').update({
        'lastMessageText': text,
        'lastMessageTimestamp': timestamp,
        'lastMessageSender': senderName,
        'lastUpdated': DateTime.now().millisecondsSinceEpoch,
      });
  }

  @override
  Future<List<ChatChannel>> loadChannels(String uid) async {
    final email = _requireUserForUid(uid).email?.trim() ?? '';
    final byId = <String, ChatChannel>{};
    try {
      final snapshot = await _realtimeDatabase.ref('chats').get();
      for (final child in snapshot.children) {
        final value = child.value;
        if (child.key == null || value is! Map) continue;
        final channel = ChatChannel.fromData(
          child.key!,
          Map<Object?, Object?>.from(value),
        );
        if (channel.name.isNotEmpty && channel.includesEmail(email)) {
          byId[channel.id] = channel;
        }
      }
    } catch (_) {
      // Firestore fallback below follows the existing Beta compatibility path.
    }
    if (byId.isEmpty) {
      try {
        final snapshot = await _firestore.collection('chat_channels').get();
        for (final doc in snapshot.docs) {
          final channel = ChatChannel.fromData(
            doc.id,
            Map<Object?, Object?>.from(doc.data()),
          );
          if (channel.name.isNotEmpty && channel.includesEmail(email)) {
            byId[channel.id] = channel;
          }
        }
      } catch (_) {
        if (byId.isEmpty) rethrow;
      }
    }
    final channels = byId.values.toList()
      ..sort((a, b) => b.lastMessageTimestamp.compareTo(a.lastMessageTimestamp));
    return channels;
  }

  List<ChatMessage> _messagesFromSnapshot(DataSnapshot snapshot, String channelId) =>
      snapshot.children
          .where((child) => child.key != null && child.value is Map)
          .map((child) => ChatMessage.fromMap(
                child.key!,
                channelId,
                Map<Object?, Object?>.from(child.value as Map),
              ))
          .toList()
        ..sort(compareChatMessages);

  ChatMessagePage _olderPage(List<ChatMessage> candidates, ChatMessage before) {
    final older = candidates
        .where((message) => compareChatMessages(message, before) < 0)
        .toList()
      ..sort(compareChatMessages);
    final hasMore = older.length > chatMessagePageSize;
    final start = hasMore ? older.length - chatMessagePageSize : 0;
    return ChatMessagePage(
      messages: List<ChatMessage>.unmodifiable(older.sublist(start)),
      hasMore: hasMore,
    );
  }

  Future<List<ChatMessage>> _loadLegacyMessages(String channelId) async {
    final snapshot = await _firestore
        .collection('chat_channels')
        .doc(channelId)
        .collection('messages')
        .orderBy('timestamp')
        .orderBy(FieldPath.documentId())
        .limitToLast(chatMessagePageSize)
        .get();
    final messages = snapshot.docs
        .map((doc) => ChatMessage.fromMap(
              doc.id,
              channelId,
              Map<Object?, Object?>.from(doc.data()),
              databaseSource: 'firestore',
            ))
        .toList()
      ..sort(compareChatMessages);
    return messages;
  }

  Future<ChatMessagePage> _loadLegacyOlderMessages(
    String channelId,
    ChatMessage before,
  ) async {
    final cursorKey = chatMessageCursorKey(before);
    final snapshot = await _firestore
        .collection('chat_channels')
        .doc(channelId)
        .collection('messages')
        .orderBy('timestamp')
        .orderBy(FieldPath.documentId())
        .endBefore([before.timestamp, cursorKey])
        .limitToLast(chatMessagePageSize + 1)
        .get();
    final messages = snapshot.docs
        .map((doc) => ChatMessage.fromMap(
              doc.id,
              channelId,
              Map<Object?, Object?>.from(doc.data()),
              databaseSource: 'firestore',
            ))
        .toList()
      ..sort(compareChatMessages);
    return _olderPage(messages, before);
  }

  @override
  Future<List<ChatMessage>> loadMessages(String uid, String channelId) async {
    _requireUserForUid(uid);
    try {
      final snapshot = await _realtimeDatabase
          .ref('chats/$channelId/messages')
          .orderByChild('timestamp')
          .limitToLast(chatMessagePageSize)
          .get();
      final messages = _messagesFromSnapshot(snapshot, channelId);
      if (messages.isNotEmpty) return messages;
    } catch (_) {
      // Try the legacy Firestore collection when RTDB is unavailable.
    }
    return _loadLegacyMessages(channelId);
  }

  @override
  Future<ChatMessagePage> loadOlderMessages({
    required String uid,
    required String channelId,
    required ChatMessage before,
  }) async {
    _requireUserForUid(uid);
    if (before.databaseSource == 'firestore') {
      return _loadLegacyOlderMessages(channelId, before);
    }
    try {
      final cursorKey = chatMessageCursorKey(before);
      final snapshot = await _realtimeDatabase
          .ref('chats/$channelId/messages')
          .orderByChild('timestamp')
          .endAt(before.timestamp, key: cursorKey)
          .limitToLast(chatMessagePageSize + 2)
          .get();
      final messages = _messagesFromSnapshot(snapshot, channelId);
      return _olderPage(messages, before);
    } catch (_) {
      // Do not mix RTDB and Firestore cursors; let the user retry this page.
      rethrow;
    }
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String uid, String channelId) async* {
    _requireUserForUid(uid);
    try {
      final query = _realtimeDatabase
          .ref('chats/$channelId/messages')
          .orderByChild('timestamp')
          .limitToLast(chatMessagePageSize);
      await for (final event in query.onValue) {
        _requireUserForUid(uid);
        final messages = _messagesFromSnapshot(event.snapshot, channelId);
        if (messages.isNotEmpty) {
          yield messages;
        } else {
          // Keep legacy Firestore data readable, without listening/writing there.
          yield await _loadLegacyMessages(channelId);
        }
      }
    } catch (_) {
      // If the RTDB stream cannot be established, retain the previous read path.
      _requireUserForUid(uid);
      yield await loadMessages(uid, channelId);
    }
  }

  @override
  Stream<List<String>> watchTyping(String uid, String channelId) async* {
    final user = _requireUserForUid(uid);
    final ownName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (user.email?.trim() ?? '');
    await for (final event
        in _realtimeDatabase.ref('typing/$channelId').onValue) {
      _requireUserForUid(uid);
      yield decodeChatTypingNames(event.snapshot.value, ownName: ownName);
    }
  }

  @override
  Future<void> setTyping(String uid, String channelId, bool isTyping) async {
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    final key = betaSafeChatEmailKey(email.isEmpty ? user.uid : email);
    final ref = _realtimeDatabase.ref('typing/$channelId/$key');
    if (!isTyping) {
      await ref.remove();
      return;
    }
    final name = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (email.isEmpty ? user.uid : email);
    await ref.set(name);
  }

  @override
  Stream<List<ChatPresence>> watchPresence(String uid, String channelId) async* {
    final user = _requireUserForUid(uid);
    final ownEmail = user.email?.trim() ?? '';
    await for (final event
        in _realtimeDatabase.ref('presence/$channelId').onValue) {
      _requireUserForUid(uid);
      yield decodeChatPresence(
        event.snapshot.value,
        ownEmail: ownEmail,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  @override
  Future<void> updatePresence(String uid, String channelId) async {
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    final key = betaSafeChatEmailKey(email.isEmpty ? user.uid : email);
    final name = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (email.isEmpty ? 'Usuario' : email);
    await _realtimeDatabase.ref('presence/$channelId/$key').set({
      'email': email,
      'name': name,
      'lastActive': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> sendText(String uid, String channelId, String text) async {
    final messageText = text.trim();
    if (messageText.isEmpty) {
      throw ArgumentError('Escribe un mensaje antes de enviarlo.');
    }
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) {
      throw StateError('La cuenta autenticada no tiene un correo disponible.');
    }
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final messageRef = _realtimeDatabase
        .ref('chats/$channelId/messages')
        .push();
    final messageId = messageRef.key;
    if (messageId == null) {
      throw StateError('Firebase no pudo generar el identificador del mensaje.');
    }
    final senderName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : email.split('@').first;

    // Beta's FirestoreChatService stores these fields at this exact RTDB path.
    // Awaiting set() is the confirmation boundary; no optimistic sent state.
    await messageRef.set(betaChatTextMessage(
      messageId: messageId,
      channelId: channelId,
      senderId: user.uid,
      senderName: senderName,
      senderEmail: email,
      text: messageText,
      timestamp: timestamp,
    ));
    await _updateChannelPreview(
      uid: uid,
      channelId: channelId,
      text: messageText,
      timestamp: timestamp,
      senderName: senderName,
    );
  }

  @override
  Future<void> toggleReaction({
    required String uid,
    required String channelId,
    required String messageId,
    required String emoji,
  }) async {
    _requireUserForUid(uid);
    if (!allowedChatReactionEmojis.contains(emoji)) {
      throw ArgumentError.value(emoji, 'emoji', 'Reacción no admitida.');
    }
    final messageRef = _realtimeDatabase.ref('chats/$channelId/messages/$messageId');
    final snapshot = await messageRef.get();
    final raw = snapshot.value;
    if (raw is! Map) {
      throw StateError('El mensaje ya no está disponible.');
    }
    final current = raw['reactions'] is String ? raw['reactions'] as String : '';
    await messageRef.update({'reactions': toggleBetaReaction(current, emoji)});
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
    if (mediaType != 'image' && mediaType != 'video' && mediaType != 'gif') {
      throw ArgumentError.value(mediaType, 'mediaType', 'Solo se admiten imágenes, videos y GIFs.');
    }
    if (mediaType == 'video' && (thumbnailPath == null || thumbnailPath.isEmpty)) {
      throw StateError('No se pudo preparar una miniatura real del video.');
    }
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) {
      throw StateError('La cuenta autenticada no tiene un correo disponible.');
    }

    final uploaded = await _mediaUploadGateway.upload(
      uid: uid,
      filePath: filePath,
      fileName: fileName,
      mimeType: mimeType,
      mediaType: mediaType,
    );
    var mediaThumbnail = mediaType == 'image' ? uploaded.publicUrl : null;
    if (mediaType == 'video') {
      final uploadedThumbnail = await _mediaUploadGateway.upload(
        uid: uid,
        filePath: thumbnailPath!,
        fileName: 'video-preview.jpg',
        mimeType: 'image/jpeg',
        mediaType: 'image',
      );
      mediaThumbnail = uploadedThumbnail.publicUrl;
    }

    // Do not target a different account if sign-out/account switching occurred during upload.
    final currentUser = _requireUserForUid(uid);
    final currentEmail = currentUser.email?.trim() ?? '';
    if (currentEmail.isEmpty || currentEmail.toLowerCase() != email.toLowerCase()) {
      throw StateError('La cuenta cambió durante la subida. Vuelve a abrir Chat.');
    }

    final captionText = caption.trim();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final senderName = currentUser.displayName?.trim().isNotEmpty == true
        ? currentUser.displayName!.trim()
        : email.split('@').first;
    final messageRef = _realtimeDatabase
        .ref('chats/$channelId/messages')
        .push();
    final messageId = messageRef.key;
    if (messageId == null) {
      throw StateError('Firebase no pudo generar el identificador del mensaje.');
    }

    final message = betaChatAttachmentMessage(
      messageId: messageId,
      channelId: channelId,
      senderId: currentUser.uid,
      senderName: senderName,
      senderEmail: email,
      caption: captionText,
      timestamp: timestamp,
      mediaType: mediaType,
      mediaUrl: uploaded.publicUrl,
      mediaThumbnail: mediaThumbnail ?? '',
    );
    // RTDB is the primary write. Upload completion alone is not success; await set().
    await messageRef.set(message);
    await _updateChannelPreview(
      uid: uid,
      channelId: channelId,
      text: message['text'] as String,
      timestamp: timestamp,
      senderName: senderName,
    );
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
    final normalizedMime = mimeType.split(';').first.trim().toLowerCase();
    if (normalizedMime != 'audio/ogg' && normalizedMime != 'audio/opus' && normalizedMime != 'audio/mp4') {
      throw const FormatException('Formato de nota de voz no admitido.');
    }
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) throw StateError('La cuenta autenticada no tiene un correo disponible.');
    final extension = normalizedMime == 'audio/mp4' ? 'm4a' : 'ogg';
    final uploaded = await _mediaUploadGateway.upload(
      uid: uid,
      filePath: filePath,
      fileName: 'voice-note.$extension',
      mimeType: normalizedMime,
      mediaType: 'audio',
    );
    final currentUser = _requireUserForUid(uid);
    if ((currentUser.email?.trim() ?? '').toLowerCase() != email.toLowerCase()) {
      throw StateError('La cuenta cambió durante la subida. Vuelve a abrir Chat.');
    }
    final senderName = currentUser.displayName?.trim().isNotEmpty == true
        ? currentUser.displayName!.trim()
        : email.split('@').first;
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final messageRef = _realtimeDatabase.ref('chats/$channelId/messages').push();
    final messageId = messageRef.key;
    if (messageId == null) throw StateError('Firebase no pudo generar el identificador del mensaje.');
    final message = betaChatVoiceNoteMessage(
      messageId: messageId,
      channelId: channelId,
      senderId: currentUser.uid,
      senderName: senderName,
      senderEmail: email,
      timestamp: timestamp,
      mediaUrl: uploaded.publicUrl,
      durationMs: durationMs,
      waveform: waveform,
    );
    await messageRef.set(message);
    await _updateChannelPreview(
      uid: uid, channelId: channelId, text: message['text'] as String,
      timestamp: timestamp, senderName: senderName,
    );
  }
}

String _string(Object? value) => value is String ? value : '';
String? _nullableString(Object? value) => value is String ? value : null;
int _integer(Object? value) => value is num ? value.toInt() : 0;
List<double> _asDoubleList(Object? value) => value is List
    ? value.whereType<num>().map((sample) => sample.toDouble()).where((sample) => sample.isFinite && sample >= 0 && sample <= 1).take(48).toList()
    : const [];

Map<Object?, Object?>? _latestMessageMap(Object? value) {
  if (value is! Map) return null;
  Map<Object?, Object?>? latest;
  var latestTimestamp = -1;
  for (final candidate in value.values) {
    if (candidate is! Map) continue;
    final message = Map<Object?, Object?>.from(candidate);
    final timestamp = _integer(message['timestamp']);
    if (timestamp >= latestTimestamp) {
      latest = message;
      latestTimestamp = timestamp;
    }
  }
  return latest;
}

