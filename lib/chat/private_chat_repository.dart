import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import '../social/social_repository.dart';
import 'private_chat_conversation.dart';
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
  });
}

/// Stores private conversations outside the legacy, broadly-readable chats path.
class FirebasePrivateChatRepository implements PrivateChatRepository {
  FirebasePrivateChatRepository({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
    int Function()? clock,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _database = database ??
            FirebaseDatabase.instanceFor(
              app: (auth ?? FirebaseAuth.instance).app,
              databaseURL: omniRealtimeDatabaseUrl,
            ),
        _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;
  final int Function() _clock;

  void _requireUid(String uid) {
    final current = _auth.currentUser;
    if (uid.trim().isEmpty || current == null || current.uid != uid) {
      throw StateError('La sesión cambió; vuelve a abrir el chat privado.');
    }
  }

  Future<void> _requireMembership(String uid, String conversationId) async {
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
    final result = await metaRef.runTransaction((current) {
      if (current == null) return Transaction.success(payload);
      if (current is! Map) return Transaction.abort();
      final data = Map<Object?, Object?>.from(current);
      final members = data['members'];
      if (members is! Map ||
          members[request.requesterUid] != true ||
          members[request.targetUid] != true ||
          data['participantA'] != payload['participantA'] ||
          data['participantB'] != payload['participantB']) {
        return Transaction.abort();
      }
      return Transaction.success(current);
    }, applyLocally: false);
    _requireUid(currentUid);
    if (!result.committed) {
      throw StateError('No se pudo verificar la conversación privada.');
    }
    await _requireMembership(currentUid, id);
    return id;
  }

  @override
  Stream<List<PrivateChatMessage>> watchMessages({
    required String currentUid,
    required String conversationId,
  }) async* {
    await _requireMembership(currentUid, conversationId);
    await for (final event
        in _database.ref('privateChats/$conversationId/messages').onValue) {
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
          // Ignore malformed messages; database rules remain authoritative.
        }
      }
      messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      yield messages;
    }
  }

  @override
  Future<void> sendText({
    required String currentUid,
    required String conversationId,
    required String text,
  }) async {
    await _requireMembership(currentUid, conversationId);
    final payload = privateChatMessagePayload(
      senderUid: currentUid,
      text: text,
      timestamp: _clock(),
    );
    final messageRef =
        _database.ref('privateChats/$conversationId/messages').push();
    if (messageRef.key == null) {
      throw StateError('Firebase no pudo generar el identificador del mensaje.');
    }
    await messageRef.set(payload);
    _requireUid(currentUid);
  }
}
