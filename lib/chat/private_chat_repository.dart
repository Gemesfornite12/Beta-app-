import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'chat_repository.dart';
import 'chat_media_upload.dart';
import 'chat_poll.dart';
import 'chat_outbox.dart';
import 'stream_chat_bridge.dart';

import 'private_chat_conversation.dart';
import 'private_chat_presence.dart';
import 'private_chat_request.dart';

abstract interface class PrivateChatRepository {
  Future<String> ensureConversation({
    required String currentUid,
    required PrivateChatRequest request,
  });

  Stream<List<PrivateChatMessage>> watchMessages({
    required String currentUid,
    required String conversationId,
  });

  Future<void> createPoll({
    required String currentUid,
    required String conversationId,
    required String channelName,
    required ChatPollDraft draft,
  });

  Future<void> castPollVote({
    required String currentUid,
    required String conversationId,
    required String messageId,
    required String pollId,
    required String optionId,
  });

  Future<void> sendText({
    required String currentUid,
    required String conversationId,
    required String text,
    String? parentId,
  });

  Stream<PrivateChatPresence> watchPresence({required String currentUid, required String conversationId, required String peerUid});
  Stream<PrivateChatTyping> watchTyping({required String currentUid, required String conversationId, required String peerUid});
  Stream<bool> watchConnection();
  Future<void> markOnline({required String currentUid, required String conversationId});
  Future<void> markOffline({required String currentUid, required String conversationId});
  Future<void> setTyping({required String currentUid, required String conversationId, required bool isTyping});
}

/// Stores private conversations outside the legacy, broadly-readable chats path.
class FirebasePrivateChatRepository implements PrivateChatRepository {
  FirebasePrivateChatRepository({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
    int Function()? clock,
    ChatOutboxStore? outboxStore,
    ChatMediaUploadGateway? mediaUploadGateway,
    StreamChatBridge? streamChatBridge,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _database = database ??
            FirebaseDatabase.instanceFor(
              app: (auth ?? FirebaseAuth.instance).app,
              databaseURL: omniRealtimeDatabaseUrl,
            ),
        _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
        _outboxStore = outboxStore ?? ChatOutboxStore(),
        _mediaUploadGateway = mediaUploadGateway ?? FirebaseChatMediaUploadGateway(auth: auth ?? FirebaseAuth.instance),
        _streamChatBridge = streamChatBridge ?? StreamChatBridge.instance;

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;
  final int Function() _clock;
  final ChatOutboxStore _outboxStore;
  final ChatMediaUploadGateway _mediaUploadGateway;
  final StreamChatBridge _streamChatBridge;

  void _requireUid(String uid) {
    final current = _auth.currentUser;
    if (uid.trim().isEmpty || current == null || current.uid != uid) {
      throw StateError('La sesión cambió; vuelve a abrir el chat privado.');
    }
  }

  Future<List<String>> _requireMembership(String uid, String conversationId) async {
    _requireUid(uid);
    final snapshot =
        await _database.ref('privateChats/$conversationId/meta').get();
    _requireUid(uid);
    final value = snapshot.value;
    if (value is! Map) {
      throw StateError('La conversación privada no existe o no está autorizada.');
    }
    final members = value['members'];
    if (members is! Map || members[uid] != true) {
      throw StateError('No eres participante de esta conversación privada.');
    }
    return privateChatMemberUids(members, uid);
  }

  @override
  Future<String> ensureConversation({
    required String currentUid,
    required PrivateChatRequest request,
  }) async {
    _requireUid(currentUid);
    if (request.status != PrivateChatRequestStatus.accepted ||
        (currentUid != request.requesterUid &&
            currentUid != request.targetUid)) {
      throw StateError('Solo los participantes pueden abrir una solicitud aceptada.');
    }
    final id = privateChatConversationId(
      request.requesterUid,
      request.targetUid,
    );
    final metaRef = _database.ref('privateChats/$id/meta');
    final payload = privateChatConversationMetaPayload(
      request: request,
      timestamp: _clock(),
    );
    try {
      // A direct create avoids requiring broad read access to a not-yet-created
      // metadata node. Emulator/production rules authorize this only when the
      // matching request is already accepted.
      await metaRef.set(payload);
    } catch (_) {
      // Re-opening an existing conversation is allowed only to its members.
      final existing = await metaRef.get();
      final value = existing.value;
      if (value is! Map) rethrow;
      final data = Map<Object?, Object?>.from(value);
      final members = data['members'];
      if (members is! Map ||
          members[request.requesterUid] != true ||
          members[request.targetUid] != true ||
          data['participantA'] != payload['participantA'] ||
          data['participantB'] != payload['participantB']) {
        throw StateError('No se pudo verificar la conversación privada.');
      }
    }
    _requireUid(currentUid);
    await _requireMembership(currentUid, id);
    return id;
  }

  @override
  Stream<List<PrivateChatMessage>> watchMessages({
    required String currentUid,
    required String conversationId,
  }) async* {
    _requireUid(currentUid);
    final user = _auth.currentUser;
    if (user == null || user.uid != currentUid) {
      throw StateError('La sesión Firebase cambió.');
    }
    List<PrivateChatMessage> firebaseMessages = const [];
    List<PrivateChatMessage> firebasePollMessages = const [];
    List<PrivateChatMessage> streamMessages = const [];
    final controller = StreamController<List<PrivateChatMessage>>();

    void emitMerged() {
      final byId = <String, PrivateChatMessage>{};
      for (final message in [...firebaseMessages, ...firebasePollMessages, ...streamMessages]) {
        final existing = byId[message.id];
        if (existing == null || message.timestamp >= existing.timestamp) {
          byId[message.id] = message;
        }
      }
      final merged = byId.values.toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      if (!controller.isClosed) controller.add(merged);
    }

    final firebaseSubscription = _database
        .ref('privateChats/$conversationId/messages')
        .onValue
        .listen(
      (event) {
        try {
          _requireUid(currentUid);
          final messages = <PrivateChatMessage>[];
          for (final child in event.snapshot.children) {
            if (child.key == null || child.value is! Map) continue;
            try {
              messages.add(PrivateChatMessage.fromMap(
                child.key!,
                Map<Object?, Object?>.from(child.value as Map),
              ));
            } on FormatException {
              // Ignore malformed records without dropping the live stream.
            }
          }
          firebaseMessages = messages;
          emitMerged();
        } catch (_) {
          // Stream remains available when RTDB is disconnected.
        }
      },
      onError: (_) {},
    );

    final pollSubscription = _database
        .ref('privateChats/$conversationId/polls')
        .onValue
        .listen((event) {
      try {
        _requireUid(currentUid);
        final messages = <PrivateChatMessage>[];
        for (final child in event.snapshot.children) {
          if (child.value is! Map) continue;
          final value = Map<Object?, Object?>.from(child.value as Map);
          final poll = chatPollFromRtdbPayload(value);
          final messageId = value['messageId'];
          final createdBy = value['createdBy'];
          final createdAt = value['createdAt'];
          if (poll == null || messageId is! String ||
              createdBy is! String || createdAt is! num) continue;
          try {
            messages.add(PrivateChatMessage.fromMap(messageId, {
              'senderUid': createdBy,
              'text': '',
              'timestamp': createdAt,
              'poll': poll.toJson(),
            }));
          } on FormatException {
            // Ignore malformed poll mirrors without dropping chat updates.
          }
        }
        firebasePollMessages = messages;
        emitMerged();
      } catch (_) {
        // Stream remains available when RTDB is disconnected.
      }
    }, onError: (_) {});

    StreamSubscription<List<Map<String, Object?>>>? streamSubscription;
    try {
      final stream = await _streamChatBridge.watchExistingMessages(
        uid: currentUid,
        displayName: user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : (user.email?.split('@').first ?? currentUid),
        channelId: conversationId,
      );
      streamSubscription = stream.listen(
        (items) {
          streamMessages = items.map((item) {
            final id = item['id'] as String? ?? '';
            return PrivateChatMessage.fromMap(id, {
              'senderUid': item['senderId'],
              'text': item['text'],
              'timestamp': item['timestamp'],
              'parentId': item['parentId'],
              'mediaType': item['mediaType'],
              'mediaUrl': item['mediaUrl'],
              'mediaThumbnail': item['mediaThumbnail'],
              'fileName': item['fileName'],
              'audioDurationMs': item['audioDurationMs'],
              'audioWaveform': item['audioWaveform'],
              'poll': item['poll'],
              'reactions': item['reactions'],
              'reactionByUid': item['reactionByUid'],
            });
          }).toList(growable: false);
          emitMerged();
        },
        onError: (_) {},
      );
    } catch (_) {
      // Keep the RTDB source active for legacy or not-yet-migrated channels.
    }

    try {
      await for (final messages in controller.stream) {
        yield messages;
      }
    } finally {
      await firebaseSubscription.cancel();
      await pollSubscription.cancel();
      await streamSubscription?.cancel();
      await controller.close();
    }
  }


  /// Sends media through the durable outbox to Stream and the private RTDB path.
  /// Membership is checked before any local enqueue, upload or Stream operation.
  Future<void> sendAttachment({
    required String currentUid,
    required String conversationId,
    required String filePath,
    required String fileName,
    required String mimeType,
    required String mediaType,
    String? thumbnailPath,
    String caption = '',
    int audioDurationMs = 0,
    List<double> audioWaveform = const [],
  }) async {
    _requireUid(currentUid);
    const allowed = {'image', 'video', 'gif', 'document', 'audio'};
    if (!allowed.contains(mediaType)) throw ArgumentError.value(mediaType, 'mediaType');
    if (mediaType == 'video' && (thumbnailPath == null || thumbnailPath.isEmpty)) {
      throw StateError('No se pudo preparar una miniatura real del video.');
    }
    if (mediaType == 'audio' && (audioDurationMs <= 0 || audioWaveform.length > 48 ||
        audioWaveform.any((v) => !v.isFinite || v < 0 || v > 1))) {
      throw const FormatException('Metadatos de nota de voz no válidos.');
    }
    final memberUids = await _requireMembership(currentUid, conversationId);
    _requireUid(currentUid);
    final timestamp = _clock();
    final queued = await _outboxStore.enqueueAttachment(
      uid: currentUid, channelId: conversationId, channelType: 'private',
      filePath: filePath, fileName: fileName, mimeType: mimeType,
      mediaType: mediaType, thumbnailPath: thumbnailPath,
      caption: caption, timestamp: timestamp,
    );
    final uploaded = await _mediaUploadGateway.upload(
      uid: currentUid, filePath: queued.localFilePath!, fileName: fileName,
      mimeType: mimeType, mediaType: mediaType,
    );
    String? thumbnailUrl;
    if (mediaType == 'video') {
      final preview = await _mediaUploadGateway.upload(
        uid: currentUid, filePath: queued.localThumbnailPath!,
        fileName: 'video-preview.jpg', mimeType: 'image/jpeg', mediaType: 'image',
      );
      thumbnailUrl = preview.publicUrl;
    } else if (mediaType == 'image') {
      thumbnailUrl = uploaded.publicUrl;
    }
    await _outboxStore.saveUploadedMedia(
      uid: currentUid, id: queued.id, mediaUrl: uploaded.publicUrl,
      thumbnailUrl: thumbnailUrl,
    );
    final user = _auth.currentUser;
    if (user == null || user.uid != currentUid) {
      throw StateError('La sesión cambió durante la subida.');
    }
    final displayName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim() : (user.email?.split('@').first ?? currentUid);
    final payload = privateChatMessagePayload(
      senderUid: currentUid, text: caption, timestamp: timestamp,
      mediaType: mediaType, mediaUrl: uploaded.publicUrl,
      mediaThumbnail: thumbnailUrl, fileName: fileName,
      audioDurationMs: audioDurationMs, audioWaveform: audioWaveform,
    );
    var streamDelivered = false;
    try {
      await _streamChatBridge.sendAttachment(
        uid: currentUid, displayName: displayName,
        channelId: conversationId, channelName: 'Conversación privada',
        memberUids: memberUids, messageId: queued.id,
        caption: caption.trim(), mediaType: mediaType,
        mediaUrl: uploaded.publicUrl, mimeType: mimeType,
        thumbnailUrl: thumbnailUrl, fileName: fileName,
        audioDurationMs: audioDurationMs, audioWaveform: audioWaveform,
      );
      streamDelivered = true;
    } catch (_) {
      // Firebase remains an independent delivery destination.
    }
    if (streamDelivered) {
      await _outboxStore.markSynced(uid: currentUid, id: queued.id, destination: 'stream');
    }
    var firebaseDelivered = false;
    try {
      await _database.ref('privateChats/$conversationId/messages').child(queued.id).set(payload);
      await _outboxStore.markSynced(uid: currentUid, id: queued.id, destination: 'firebase');
      firebaseDelivered = true;
    } catch (_) {
      if (!streamDelivered) rethrow;
    }
    if (!streamDelivered && !firebaseDelivered) {
      throw StateError('El archivo quedó pendiente en el almacenamiento local.');
    }
    _requireUid(currentUid);
  }

  @override
  Future<void> createPoll({
    required String currentUid,
    required String conversationId,
    required String channelName,
    required ChatPollDraft draft,
  }) async {
    final memberUids = await _requireMembership(currentUid, conversationId);
    final user = _auth.currentUser;
    if (user == null || user.uid != currentUid) {
      throw StateError('La sesión cambió; vuelve a abrir la conversación.');
    }
    final messageId = _database.ref('privateChats/$conversationId/messages').push().key;
    if (messageId == null) throw StateError('Firebase no pudo generar el ID de la encuesta.');
    final displayName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (user.email?.split('@').first ?? currentUid);
    final poll = await _streamChatBridge.createPoll(
      uid: currentUid,
      displayName: displayName,
      channelId: conversationId,
      channelName: channelName,
      memberUids: memberUids,
      messageId: messageId,
      draft: draft,
    );
    _requireUid(currentUid);
    try {
      final payload = chatPollRtdbPayload(
        poll: poll,
        messageId: messageId,
        createdBy: currentUid,
        createdAt: _clock(),
      );
      await _database.ref('privateChats/$conversationId/polls/${poll.id}').set(payload);
      _requireUid(currentUid);
    } catch (error) {
      throw StateError('Encuesta creada en Stream, pero Firebase no confirmó su copia. Sincronización parcial; detalle: $error');
    }
  }

  @override
  Future<void> castPollVote({
    required String currentUid,
    required String conversationId,
    required String messageId,
    required String pollId,
    required String optionId,
  }) async {
    await _requireMembership(currentUid, conversationId);
    final pollSnapshot = await _database.ref('privateChats/$conversationId/polls/$pollId').get();
    final pollValue = pollSnapshot.value;
    if (pollValue is! Map || pollValue['messageId'] != messageId ||
        pollValue['options'] is! Map ||
        !(pollValue['options'] as Map).containsKey(optionId)) {
      throw StateError('La encuesta u opción no existe en Firebase.');
    }
    await _streamChatBridge.castPollVote(
      uid: currentUid,
      channelId: conversationId,
      messageId: messageId,
      pollId: pollId,
      optionId: optionId,
    );
    _requireUid(currentUid);
    try {
      await _database.ref('privateChats/$conversationId/polls/$pollId/votes/$currentUid').set(
        chatPollVoteRtdbPayload(optionId: optionId, votedAt: _clock()),
      );
      _requireUid(currentUid);
    } catch (error) {
      throw StateError('Voto confirmado en Stream, pero Firebase no confirmó su copia. Sincronización parcial; detalle: $error');
    }
  }

  @override
  Future<void> sendText({
    required String currentUid,
    required String conversationId,
    required String text,
    String? parentId,
  }) async {
    _requireUid(currentUid);
    final normalized = text.trim();
    if (normalized.isEmpty) throw ArgumentError('Escribe un mensaje.');
    // Fail closed: do not enqueue or send unless RTDB confirms participation.
    final memberUids = await _requireMembership(currentUid, conversationId);
    _requireUid(currentUid);
    final timestamp = _clock();
    final payload = privateChatMessagePayload(
      senderUid: currentUid,
      text: normalized,
      timestamp: timestamp,
      parentId: parentId,
    );
    final queued = await _outboxStore.enqueueText(
      uid: currentUid,
      channelId: conversationId,
      channelType: 'private',
      text: normalized,
      parentId: parentId,
      timestamp: timestamp,
    );
    final user = _auth.currentUser;
    if (user == null || user.uid != currentUid) {
      throw StateError('La sesión cambió; vuelve a abrir la conversación.');
    }
    final displayName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : (user.email?.split('@').first ?? currentUid);
    var streamDelivered = false;
    try {
      await _streamChatBridge.sendText(
        uid: currentUid,
        displayName: displayName,
        channelId: conversationId,
        channelName: 'Conversación privada',
        memberUids: memberUids,
        messageId: queued.id,
        text: normalized,
        parentId: queued.parentId,
      );
      streamDelivered = true;
    } catch (_) {
      // Keep the local message and still write the Firebase backup.
    }
    if (streamDelivered) {
      await _outboxStore.markSynced(
        uid: currentUid,
        id: queued.id,
        destination: 'stream',
      );
    }
    final messageRef = _database
        .ref('privateChats/$conversationId/messages')
        .child(queued.id);
    var firebaseDelivered = false;
    try {
      await messageRef.set(payload);
      await _outboxStore.markSynced(
        uid: currentUid,
        id: queued.id,
        destination: 'firebase',
      );
      firebaseDelivered = true;
    } catch (_) {
      // A Stream acknowledgement is sufficient for live delivery; the outbox
      // retains the Firebase backup as pending for a later retry.
      if (!streamDelivered) rethrow;
    }
    if (!streamDelivered && !firebaseDelivered) {
      throw StateError('El mensaje quedó pendiente en el almacenamiento local.');
    }
    _requireUid(currentUid);
  }

  @override
  Stream<PrivateChatPresence> watchPresence({
    required String currentUid,
    required String conversationId,
    required String peerUid,
  }) async* {
    if (peerUid.trim().isEmpty || peerUid == currentUid) {
      throw ArgumentError('El otro participante debe tener un UID distinto.');
    }
    await _requireMembership(currentUid, conversationId);
    await for (final event in _database
        .ref('privateChats/$conversationId/presence/$peerUid')
        .onValue) {
      _requireUid(currentUid);
      yield PrivateChatPresence.fromMap(event.snapshot.value);
    }
  }

  @override
  Stream<PrivateChatTyping> watchTyping({
    required String currentUid,
    required String conversationId,
    required String peerUid,
  }) async* {
    if (peerUid.trim().isEmpty || peerUid == currentUid) {
      throw ArgumentError('El otro participante debe tener un UID distinto.');
    }
    await _requireMembership(currentUid, conversationId);
    final reference =
        _database.ref('privateChats/$conversationId/typing/$peerUid');
    await for (final typing in _watchTypingReference(reference)) {
      _requireUid(currentUid);
      yield typing;
    }
  }

  Stream<PrivateChatTyping> _watchTypingReference(DatabaseReference reference) {
    late StreamController<PrivateChatTyping> controller;
    StreamSubscription<DatabaseEvent>? subscription;
    Timer? expiryTimer;
    controller = StreamController<PrivateChatTyping>(
      onListen: () {
        subscription = reference.onValue.listen((event) {
          expiryTimer?.cancel();
          final now = DateTime.now();
          final typing = PrivateChatTyping.fromMap(event.snapshot.value, now: now);
          controller.add(typing);
          if (typing.isTyping) {
            final elapsed = now.millisecondsSinceEpoch -
                typing.updatedAtMilliseconds;
            final remaining = Duration(
              milliseconds: const Duration(seconds: 8).inMilliseconds - elapsed,
            );
            expiryTimer = Timer(
              remaining.isNegative ? Duration.zero : remaining,
              () => controller.add(PrivateChatTyping.inactive),
            );
          }
        }, onError: controller.addError);
      },
      onCancel: () async {
        expiryTimer?.cancel();
        await subscription?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<bool> watchConnection() => _database
      .ref('.info/connected')
      .onValue
      .map((event) => event.snapshot.value == true);

  @override
  Future<void> markOnline({
    required String currentUid,
    required String conversationId,
  }) async {
    await _requireMembership(currentUid, conversationId);
    final presence = _database
        .ref('privateChats/$conversationId/presence/$currentUid');
    final typing = _database
        .ref('privateChats/$conversationId/typing/$currentUid');
    await presence.onDisconnect().set({
      'online': false,
      'lastSeen': ServerValue.timestamp,
    });
    await typing.onDisconnect().set({
      'isTyping': false,
      'updatedAt': ServerValue.timestamp,
    });
    await presence.set({
      'online': true,
      'lastSeen': ServerValue.timestamp,
    });
    _requireUid(currentUid);
  }

  @override
  Future<void> markOffline({
    required String currentUid,
    required String conversationId,
  }) async {
    await _requireMembership(currentUid, conversationId);
    final presence = _database
        .ref('privateChats/$conversationId/presence/$currentUid');
    final typing = _database
        .ref('privateChats/$conversationId/typing/$currentUid');
    await presence.onDisconnect().cancel();
    await typing.onDisconnect().cancel();
    await presence.set({
      'online': false,
      'lastSeen': ServerValue.timestamp,
    });
    await typing.set({
      'isTyping': false,
      'updatedAt': ServerValue.timestamp,
    });
  }

  @override
  Future<void> setTyping({
    required String currentUid,
    required String conversationId,
    required bool isTyping,
  }) async {
    await _requireMembership(currentUid, conversationId);
    final reference =
        _database.ref('privateChats/$conversationId/typing/$currentUid');
    if (isTyping) {
      await reference.onDisconnect().set({
        'isTyping': false,
        'updatedAt': ServerValue.timestamp,
      });
    } else {
      await reference.onDisconnect().cancel();
    }
    await reference.set({
      'isTyping': isTyping,
      'updatedAt': ServerValue.timestamp,
    });
    _requireUid(currentUid);
  }
}

