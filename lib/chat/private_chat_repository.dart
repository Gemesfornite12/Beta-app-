import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'chat_repository.dart';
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
    StreamChatBridge? streamChatBridge,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _database = database ??
            FirebaseDatabase.instanceFor(
              app: (auth ?? FirebaseAuth.instance).app,
              databaseURL: omniRealtimeDatabaseUrl,
            ),
        _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
        _outboxStore = outboxStore ?? ChatOutboxStore(),
        _streamChatBridge = streamChatBridge ?? StreamChatBridge.instance;

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;
  final int Function() _clock;
  final ChatOutboxStore _outboxStore;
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
    return members.entries
        .where((entry) => entry.value == true && entry.key is String)
        .map((entry) => entry.key as String)
        .toList(growable: false);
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
    List<PrivateChatMessage> streamMessages = const [];
    final controller = StreamController<List<PrivateChatMessage>>();

    void emitMerged() {
      final byId = <String, PrivateChatMessage>{};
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
      await streamSubscription?.cancel();
      await controller.close();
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
    List<String> memberUids;
    try {
      memberUids = await _requireMembership(currentUid, conversationId);
    } catch (_) {
      // If RTDB is unavailable, Stream must independently confirm membership.
      memberUids = const [];
    }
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

