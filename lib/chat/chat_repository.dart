import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'chat_media_upload.dart';
import 'chat_message_schema.dart';
import 'chat_outbox.dart';
import 'stream_chat_bridge.dart';

const omniRealtimeDatabaseUrl =
    'https://omnistudio-caaf5-default-rtdb.firebaseio.com';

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
    String creatorEmail = '',
    List<Object?> members = const [],
    List<String> memberUids = const [],
    String creatorUid = '',
  })  : _membershipCreatorEmail = creatorEmail,
        _membershipMembers = members,
        _memberUids = memberUids,
        _creatorUid = creatorUid;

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
  final String _membershipCreatorEmail;
  final List<Object?> _membershipMembers;
  final List<String> _memberUids;

  List<String> get memberEmails {
    final emails = <String>{
      _membershipCreatorEmail.trim().toLowerCase(),
      for (final member in _membershipMembers)
        if (member is Map && member['email'] is String)
          (member['email'] as String).trim().toLowerCase(),
    };
    emails.removeWhere((email) => email.isEmpty);
    return emails.toList(growable: false);
  }

  factory ChatChannel.fromMap(String key, Map<Object?, Object?> map) =>
      ChatChannel.fromData(key, map);

  List<String> get memberUids => {
        ..._memberUids,
        if (_creatorUid.trim().isNotEmpty) _creatorUid.trim(),
      }.toList(growable: false);

  bool includesUid(String uid) => uid.isNotEmpty && (_memberUids.contains(uid) || _creatorUid == uid);

  final String _creatorUid;

  bool includesEmail(String email) {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return false;
    return _membershipMembers.any((member) {
          if (member is Map) {
            return _string(member['email']).trim().toLowerCase() ==
                normalizedEmail;
          }
          return false;
        }) ||
        _membershipCreatorEmail.trim().toLowerCase() == normalizedEmail;
  }

  static ChatChannel fromData(String key, Map<Object?, Object?> map) {
    final latest = _latestMessageMap(map['messages']);
    final storedPreview = _string(map['lastMessageText']).isNotEmpty
        ? _string(map['lastMessageText'])
        : _string(map['lastMessage']);
    final latestTimestamp = _integer(map['lastMessageTimestamp']);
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
      members: _asMembers(map['members']),
      creatorUid: _string(map['creatorUid']),
      memberUids: _asMemberUids(map['membersByUid']),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.channelId,
    required this.senderName,
    required this.senderEmail,
    this.senderId = '',
    required this.text,
    required this.timestamp,
    this.mediaType = '',
    this.mediaUrl,
    this.mediaThumbnail,
    this.mediaFileName,
    this.deliveryStatus = 'enviado',
    this.reactions = '',
    this.reactionByUid = const {},
    this.audioDurationMs = 0,
    this.audioWaveform = const [],
  });

  final String id;
  final String channelId;
  final String senderName;
  final String senderEmail;
  final String senderId;
  final String text;
  final int timestamp;
  final String mediaType;
  final String? mediaUrl;
  final String? mediaThumbnail;
  final String? mediaFileName;
  final String deliveryStatus;
  final String reactions;
  final Map<String, String> reactionByUid;
  final int audioDurationMs;

  /// Shows independent reactions when present and falls back to Beta's legacy
  /// single reaction field for older messages.
  String get reactionSummary {
    if (reactionByUid.isEmpty) return reactions;
    final counts = <String, int>{};
    for (final reaction in reactionByUid.values) {
      if (reaction.isNotEmpty) counts.update(reaction, (count) => count + 1, ifAbsent: () => 1);
    }
    return counts.entries.map((entry) => entry.value == 1 ? entry.key : '${entry.key} ${entry.value}').join('  ');
  }
  final List<double> audioWaveform;

  factory ChatMessage.fromMap(
    String key,
    String channelId,
    Map<Object?, Object?> map,
  ) => ChatMessage(
        id: _string(map['firestoreId']).isEmpty
            ? key
            : _string(map['firestoreId']),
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
        mediaFileName: _nullableString(map['fileName']),
        deliveryStatus: _string(map['deliveryStatus']).isEmpty
            ? 'enviado'
            : _string(map['deliveryStatus']),
        reactions: _string(map['reactions']),
        reactionByUid: _asReactionMap(map['reactionByUid']),
        audioDurationMs: _integer(map['audioDurationMs']),
        audioWaveform: _asDoubleList(map['audioWaveform']),
      );
}

abstract interface class ChatRepository {
  Future<List<ChatChannel>> loadChannels(String uid);
  Future<List<ChatMessage>> loadMessages(String uid, String channelId);
  Stream<List<ChatMessage>> watchMessages(String uid, String channelId);
  Future<void> sendText(String uid, String channelId, String text);
  Future<void> sendVoiceNote({required String uid, required String channelId, required String filePath, required String mimeType, required int durationMs, required List<double> waveform});
  Future<void> setReaction({
    required String uid,
    required String channelId,
    required String messageId,
    required String reaction,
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

/// Stream is the primary send destination when a channel has verified UID
/// membership. RTDB keeps the Beta-compatible backup at
/// `chats/{channelId}/messages/{messageId}`; Firestore remains read-only.
class FirebaseChatRepository implements ChatRepository {
  FirebaseChatRepository({
    FirebaseAuth? auth,
    FirebaseDatabase? realtimeDatabase,
    FirebaseFirestore? firestore,
    ChatMediaUploadGateway? mediaUploadGateway,
    ChatOutboxStore? outboxStore,
    StreamChatBridge? streamChatBridge,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _realtimeDatabase = realtimeDatabase ??
            FirebaseDatabase.instanceFor(
              app: FirebaseAuth.instance.app,
              databaseURL: omniRealtimeDatabaseUrl,
            ),
        _firestore = firestore ?? FirebaseFirestore.instance,
        _mediaUploadGateway = mediaUploadGateway ??
            FirebaseChatMediaUploadGateway(auth: auth ?? FirebaseAuth.instance),
        _outboxStore = outboxStore ?? ChatOutboxStore(),
        _streamChatBridge = streamChatBridge ?? StreamChatBridge.instance;

  final FirebaseAuth _auth;
  final FirebaseDatabase _realtimeDatabase;
  final FirebaseFirestore _firestore;
  final ChatMediaUploadGateway _mediaUploadGateway;
  final ChatOutboxStore _outboxStore;
  final StreamChatBridge _streamChatBridge;

  User _requireUserForUid(String uid) {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('La sesión cambió; vuelve a abrir Chat.');
    }
    return user;
  }

  /// Voice notes are restricted to channels with explicit UID membership.
  /// Legacy email-only channels remain available for older text/media flows,
  /// but must never authorize recording or replay of audio.
  Future<ChatChannel> _requireUidChannelMembership(String uid, String channelId) async {
    _requireUserForUid(uid);
    DataSnapshot snapshot;
    try {
      snapshot = await _realtimeDatabase.ref('chats/$channelId').get();
    } catch (_) {
      throw StateError('No se pudo verificar la membresía segura del chat.');
    }
    final value = snapshot.value;
    if (value is! Map) {
      throw StateError('No tienes acceso seguro a esta conversación.');
    }
    final channel = ChatChannel.fromData(
      channelId,
      Map<Object?, Object?>.from(value),
    );
    _requireUserForUid(uid);
    if (!channel.includesUid(uid)) {
      throw StateError('La nota de voz requiere membresía verificada por UID.');
    }
    return channel;
  }

  /// Rechecks channel membership before reading or writing messages. The feed
  /// filter is not treated as an authorization boundary; Firebase rules remain
  /// authoritative and this check provides an additional client-side guard.
  Future<ChatChannel> _requireChannelMembership(String uid, String channelId) async {
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    ChatChannel? channel;
    try {
      final snapshot = await _realtimeDatabase.ref('chats/$channelId').get();
      if (snapshot.value is Map) {
        channel = ChatChannel.fromData(
          channelId,
          Map<Object?, Object?>.from(snapshot.value as Map),
        );
      }
    } catch (_) {
      // Preserve read-only compatibility with the existing Firestore channel.
    }

    if (channel == null) {
      try {
        final doc = await _firestore.collection('chat_channels').doc(channelId).get();
        final data = doc.data();
        if (doc.exists && data != null) {
          channel = ChatChannel.fromData(
            doc.id,
            Map<Object?, Object?>.from(data),
          );
        }
      } catch (_) {
        // The final denial below is intentionally fail-closed.
      }
    }

    _requireUserForUid(uid);
    if (channel == null || (!channel.includesEmail(email) && !channel.includesUid(uid))) {
      throw StateError('No tienes acceso a esta conversación.');
    }
    return channel;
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
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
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
        if (channel.name.isNotEmpty &&
            (channel.includesEmail(email) || channel.includesUid(uid))) {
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
          if (channel.name.isNotEmpty &&
              (channel.includesEmail(email) || channel.includesUid(uid))) {
            byId[channel.id] = channel;
          }
        }
      } catch (_) {
        // Continue to Stream; it is the primary channel source during RTDB outages.
      }
    }
    try {
      final streamChannels = await _streamChatBridge.loadChannels(
        uid: uid,
        displayName: user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : (email.split('@').first.isNotEmpty ? email.split('@').first : uid),
      );
      for (final item in streamChannels) {
        final channel = ChatChannel.fromData(
          _string(item['id']),
          Map<Object?, Object?>.from(item),
        );
        if (channel.includesUid(uid)) byId[channel.id] = channel;
      }
    } catch (_) {
      // RTDB/Firestore results remain usable if Stream is temporarily unavailable.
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
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  Future<List<ChatMessage>> _loadLegacyMessages(String channelId) async {
    final snapshot = await _firestore
        .collection('chat_channels')
        .doc(channelId)
        .collection('messages')
        .orderBy('timestamp')
        .get();
    return snapshot.docs
        .map((doc) => ChatMessage.fromMap(
              doc.id,
              channelId,
              Map<Object?, Object?>.from(doc.data()),
            ))
        .toList();
  }

  @override
  Future<List<ChatMessage>> loadMessages(String uid, String channelId) async {
    try {
      await _requireChannelMembership(uid, channelId);
      final snapshot = await _realtimeDatabase
          .ref('chats/$channelId/messages')
          .get();
      final messages = _messagesFromSnapshot(snapshot, channelId);
      if (messages.isNotEmpty) return messages;
    } catch (_) {
      // Fall through to legacy history and then Stream.
    }
    try {
      final legacyMessages = await _loadLegacyMessages(channelId);
      if (legacyMessages.isNotEmpty) return legacyMessages;
    } catch (_) {
      // Stream is the independent history source when Firebase is unavailable.
    }
    final user = _requireUserForUid(uid);
    final stream = await _streamChatBridge.watchExistingMessages(
      uid: uid,
      displayName: user.displayName?.trim().isNotEmpty == true
          ? user.displayName!.trim()
          : (user.email?.split('@').first ?? uid),
      channelId: channelId,
    );
    final items = await stream.first;
    return items
        .map((item) => ChatMessage.fromMap(
              _string(item['id']),
              channelId,
              Map<Object?, Object?>.from(item),
            ))
        .toList(growable: false)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  @override
  Stream<List<ChatMessage>> watchMessages(
    String uid,
    String channelId,
  ) async* {
    final user = _requireUserForUid(uid);
    List<ChatMessage> firebaseMessages = const [];
    List<ChatMessage> streamMessages = const [];
    final controller = StreamController<List<ChatMessage>>();

    void emitMerged() {
      final byId = <String, ChatMessage>{};
      for (final message in [...firebaseMessages, ...streamMessages]) {
        final existing = byId[message.id];
        if (existing == null || message.timestamp >= existing.timestamp) {
          byId[message.id] = message;
        }
      }
      final merged = byId.values.toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      if (!controller.isClosed) controller.add(merged);
    }

    final firebaseSubscription = _realtimeDatabase
        .ref('chats/$channelId/messages')
        .onValue
        .listen(
      (event) {
        try {
          _requireUserForUid(uid);
          firebaseMessages = _messagesFromSnapshot(event.snapshot, channelId);
          emitMerged();
        } catch (_) {
          // Stream remains an independent live source during RTDB outages.
        }
      },
      onError: (_) async {
        try {
          firebaseMessages = await loadMessages(uid, channelId);
          emitMerged();
        } catch (_) {
          // Preserve the last good snapshot and continue listening to Stream.
        }
      },
    );

    StreamSubscription<List<Map<String, Object?>>>? streamSubscription;
    try {
      final stream = await _streamChatBridge.watchExistingMessages(
        uid: uid,
        displayName: user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : (user.email?.split('@').first ?? uid),
        channelId: channelId,
      );
      streamSubscription = stream.listen(
        (items) {
          streamMessages = items
              .map((item) => ChatMessage.fromMap(
                    _string(item['id']),
                    channelId,
                    Map<Object?, Object?>.from(item),
                  ))
              .toList(growable: false);
          emitMerged();
        },
        onError: (_) {
          // Firebase remains the independent live source if Stream is offline.
        },
      );
    } catch (_) {
      // Firebase remains readable for legacy channels or temporary Stream errors.
    }

    try {
      await for (final messages in controller.stream) {
        yield messages;
      }
    } finally {
      await firebaseSubscription.cancel();
      await streamSubscription?.cancel();
      await controller.close();
    }
  }

  /// Stores one emoji reaction in a UID-scoped child, preserving Beta's
  /// legacy single-value field for old clients and messages.
  @override
  Future<void> setReaction({
    required String uid,
    required String channelId,
    required String messageId,
    required String reaction,
  }) async {
    await _requireChannelMembership(uid, channelId);
    const allowed = {'', '😀', '😂', '😍', '👍', '❤️', '😮', '😢', '🙏'};
    if (!allowed.contains(reaction)) {
      throw ArgumentError('Reacción no válida.');
    }
    // Stream is the primary chat backend. Mirror the same confirmed
    // reaction to RTDB so legacy clients retain their existing message schema.
    await _streamChatBridge.setReaction(
      uid: uid,
      channelId: channelId,
      messageId: messageId,
      reaction: reaction,
    );
    await _realtimeDatabase
        .ref('chats/$channelId/messages/$messageId')
        .update({'reactionByUid/$uid': reaction.isEmpty ? null : reaction});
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

    // Persist locally before any remote request. The ID is reused as the RTDB
    // key and later by Stream, so a retry updates the same logical message.
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final queued = await _outboxStore.enqueueText(
      uid: uid,
      channelId: channelId,
      text: messageText,
      timestamp: timestamp,
    );
    ChatChannel? channel;
    try {
      channel = await _requireChannelMembership(uid, channelId);
    } catch (_) {
      // Stream verifies existing channel membership when RTDB is unavailable.
    }
    final senderName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : email.split('@').first;
    final messageRef = _realtimeDatabase
        .ref('chats/$channelId/messages')
        .child(queued.id);

    var streamDelivered = false;
    try {
      await _streamChatBridge.sendText(
        uid: uid,
        displayName: senderName,
        channelId: channelId,
        channelName: channel?.name ?? '',
        memberUids: channel?.memberUids ?? const [],
        messageId: queued.id,
        text: messageText,
      );
      streamDelivered = true;
    } catch (_) {
      // Keep the local item and attempt Firebase even if Stream is unavailable
      // or this legacy channel still lacks complete UID membership.
    }
    if (streamDelivered) {
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'stream',
      );
    }
    var firebaseDelivered = false;
    try {
      await messageRef.set({
        'firestoreId': queued.id,
        'channelId': channelId,
        'senderId': uid,
        'senderName': senderName,
        'senderEmail': email,
        'text': messageText,
        'timestamp': timestamp,
        'mediaType': '',
        'reactions': '',
        'deliveryStatus': 'enviado',
        'sentTimestamp': timestamp,
      });
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'firebase',
      );
      firebaseDelivered = true;
      await _updateChannelPreview(
        uid: uid,
        channelId: channelId,
        text: messageText,
        timestamp: timestamp,
        senderName: senderName,
      );
    } catch (_) {
      if (!streamDelivered) rethrow;
    }
    if (!streamDelivered && !firebaseDelivered) {
      throw StateError('El mensaje quedó pendiente en el almacenamiento local.');
    }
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
    if (!const {'audio/ogg', 'audio/opus', 'audio/mp4'}.contains(normalizedMime)) {
      throw const FormatException('Formato de nota de voz no admitido.');
    }
    if (durationMs <= 0 ||
        waveform.length > 48 ||
        waveform.any((x) => !x.isFinite || x < 0 || x > 1)) {
      throw const FormatException('Duración o forma de onda no válida.');
    }
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) {
      throw StateError('La cuenta autenticada no tiene un correo disponible.');
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final extension = normalizedMime == 'audio/mp4' ? 'm4a' : 'ogg';
    final queued = await _outboxStore.enqueueAttachment(
      uid: uid,
      channelId: channelId,
      filePath: filePath,
      fileName: 'voice-note.$extension',
      mimeType: normalizedMime,
      mediaType: 'audio',
      caption: '',
      timestamp: timestamp,
    );
    ChatChannel? channel;
    try {
      channel = await _requireUidChannelMembership(uid, channelId);
    } catch (_) {
      // Stream validates membership independently if RTDB is unavailable.
    }
    final uploaded = await _mediaUploadGateway.upload(
      uid: uid,
      filePath: queued.localFilePath!,
      fileName: queued.fileName,
      mimeType: normalizedMime,
      mediaType: 'audio',
    );
    await _outboxStore.saveUploadedMedia(
      uid: uid,
      id: queued.id,
      mediaUrl: uploaded.publicUrl,
    );
    final currentUser = _requireUserForUid(uid);
    final currentEmail = currentUser.email?.trim() ?? '';
    if (currentEmail.isEmpty ||
        currentEmail.toLowerCase() != email.toLowerCase()) {
      throw StateError('La cuenta cambió durante la subida. Vuelve a abrir Chat.');
    }
    final senderName = currentUser.displayName?.trim().isNotEmpty == true
        ? currentUser.displayName!.trim()
        : email.split('@').first;
    final payload = betaChatVoiceNoteMessage(
      messageId: queued.id,
      channelId: channelId,
      senderId: currentUser.uid,
      senderName: senderName,
      senderEmail: email,
      timestamp: timestamp,
      mediaUrl: uploaded.publicUrl,
      durationMs: durationMs,
      waveform: waveform,
    );
    var streamDelivered = false;
    try {
      await _streamChatBridge.sendAttachment(
        uid: uid,
        displayName: senderName,
        channelId: channelId,
        channelName: channel?.name ?? '',
        memberUids: channel?.memberUids ?? const [],
        messageId: queued.id,
        caption: payload['text'] as String,
        mediaType: 'audio',
        mediaUrl: uploaded.publicUrl,
        mimeType: normalizedMime,
        fileName: 'voice-note.$extension',
        audioDurationMs: durationMs,
        audioWaveform: waveform,
      );
      streamDelivered = true;
    } catch (_) {
      // Keep the local recording and continue with Firebase backup.
    }
    if (streamDelivered) {
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'stream',
      );
    }
    var firebaseDelivered = false;
    try {
      await _realtimeDatabase
          .ref('chats/$channelId/messages')
          .child(queued.id)
          .set(payload);
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'firebase',
      );
      firebaseDelivered = true;
      await _updateChannelPreview(
        uid: uid,
        channelId: channelId,
        text: payload['text'] as String,
        timestamp: timestamp,
        senderName: senderName,
      );
    } catch (_) {
      if (!streamDelivered) rethrow;
    }
    if (!streamDelivered && !firebaseDelivered) {
      throw StateError('La nota de voz quedó pendiente en el almacenamiento local.');
    }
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
    if (mediaType != 'image' && mediaType != 'video' && mediaType != 'gif' && mediaType != 'document') {
      throw ArgumentError.value(
        mediaType,
        'mediaType',
        'Solo se admiten imágenes, videos, GIFs y documentos.',
      );
    }
    if (mediaType == 'video' &&
        (thumbnailPath == null || thumbnailPath.isEmpty)) {
      throw StateError('No se pudo preparar una miniatura real del video.');
    }
    final user = _requireUserForUid(uid);
    final email = user.email?.trim() ?? '';
    if (email.isEmpty) {
      throw StateError('La cuenta autenticada no tiene un correo disponible.');
    }

    // Keep a durable copy of the original and preview before starting uploads.
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final queued = await _outboxStore.enqueueAttachment(
      uid: uid,
      channelId: channelId,
      filePath: filePath,
      fileName: fileName,
      mimeType: mimeType,
      mediaType: mediaType,
      thumbnailPath: thumbnailPath,
      caption: caption,
      timestamp: timestamp,
    );
    ChatChannel? channel;
    try {
      channel = await _requireChannelMembership(uid, channelId);
    } catch (_) {
      // Stream validates membership independently if RTDB is unavailable.
    }
    final uploaded = await _mediaUploadGateway.upload(
      uid: uid,
      filePath: queued.localFilePath!,
      fileName: fileName,
      mimeType: mimeType,
      mediaType: mediaType,
    );
    var storedThumbnailUrl = mediaType == 'image' ? uploaded.publicUrl : null;
    await _outboxStore.saveUploadedMedia(
      uid: uid,
      id: queued.id,
      mediaUrl: uploaded.publicUrl,
      thumbnailUrl: storedThumbnailUrl,
    );
    var mediaThumbnail = mediaType == 'image' ? uploaded.publicUrl : null;
    if (mediaType == 'video') {
      final uploadedThumbnail = await _mediaUploadGateway.upload(
        uid: uid,
        filePath: queued.localThumbnailPath!,
        fileName: 'video-preview.jpg',
        mimeType: 'image/jpeg',
        mediaType: 'image',
      );
      mediaThumbnail = uploadedThumbnail.publicUrl;
      storedThumbnailUrl = uploadedThumbnail.publicUrl;
      await _outboxStore.saveUploadedMedia(
        uid: uid,
        id: queued.id,
        mediaUrl: uploaded.publicUrl,
        thumbnailUrl: storedThumbnailUrl,
      );
    }

    final currentUser = _requireUserForUid(uid);
    final currentEmail = currentUser.email?.trim() ?? '';
    if (currentEmail.isEmpty ||
        currentEmail.toLowerCase() != email.toLowerCase()) {
      throw StateError('La cuenta cambió durante la subida. Vuelve a abrir Chat.');
    }

    final senderName = currentUser.displayName?.trim().isNotEmpty == true
        ? currentUser.displayName!.trim()
        : email.split('@').first;
    final message = betaChatAttachmentMessage(
      messageId: queued.id,
      channelId: channelId,
      senderName: senderName,
      senderEmail: email,
      caption: caption.trim(),
      timestamp: timestamp,
      mediaType: mediaType,
      mediaUrl: uploaded.publicUrl,
      mediaThumbnail: mediaThumbnail ?? '',
      fileName: mediaType == 'document' ? fileName : null,
    );
    var streamDelivered = false;
    try {
      await _streamChatBridge.sendAttachment(
        uid: uid,
        displayName: senderName,
        channelId: channelId,
        channelName: channel?.name ?? '',
        memberUids: channel?.memberUids ?? const [],
        messageId: queued.id,
        caption: message['text'] as String,
        mediaType: mediaType,
        mediaUrl: uploaded.publicUrl,
        mimeType: mimeType,
        thumbnailUrl: mediaThumbnail,
        fileName: mediaType == 'document' ? fileName : null,
      );
      streamDelivered = true;
    } catch (_) {
      // Keep the original locally and continue with Firebase backup.
    }
    if (streamDelivered) {
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'stream',
      );
    }
    var firebaseDelivered = false;
    try {
      await _realtimeDatabase
          .ref('chats/$channelId/messages')
          .child(queued.id)
          .set(message);
      await _outboxStore.markSynced(
        uid: uid,
        id: queued.id,
        destination: 'firebase',
      );
      firebaseDelivered = true;
      await _updateChannelPreview(
        uid: uid,
        channelId: channelId,
        text: message['text'] as String,
        timestamp: timestamp,
        senderName: senderName,
      );
    } catch (_) {
      if (!streamDelivered) rethrow;
    }
    if (!streamDelivered && !firebaseDelivered) {
      throw StateError('El archivo quedó pendiente en el almacenamiento local.');
    }
  }

}

String _string(Object? value) => value is String ? value : '';
String? _nullableString(Object? value) => value is String ? value : null;
int _integer(Object? value) => value is num ? value.toInt() : 0;
List<String> _asMemberUids(Object? value) => value is Map ? value.keys.whereType<String>().toList(growable: false) : const [];
List<Object?> _asMembers(Object? value) => value is List ? value.cast<Object?>() : const [];
List<double> _asDoubleList(Object? value) => value is List ? value.whereType<num>().map((x) => x.toDouble()).where((x) => x.isFinite && x >= 0 && x <= 1).take(48).toList() : const [];
Map<String, String> _asReactionMap(Object? value) => value is Map
    ? Map<String, String>.unmodifiable({
        for (final entry in value.entries)
          if (entry.key is String && entry.value is String && (entry.value as String).isNotEmpty)
            entry.key as String: entry.value as String,
      })
    : const {};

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
