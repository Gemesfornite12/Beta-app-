import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'chat_repository.dart';

import '../social/social_repository.dart';
import 'private_chat_request.dart';

abstract interface class PrivateChatRequestRepository {
  Future<void> sendRequest({
    required String requesterUid,
    required String targetUid,
    String message = '',
  });

  Stream<List<PrivateChatRequest>> watchIncoming(String recipientUid);

  Stream<PrivateChatRequest?> watchRequest({
    required String targetUid,
    required String requesterUid,
  });

  Future<void> respond({
    required String recipientUid,
    required PrivateChatRequest request,
    required PrivateChatRequestStatus status,
  });
}

class FirebasePrivateChatRequestRepository
    implements PrivateChatRequestRepository {
  FirebasePrivateChatRequestRepository({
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
      throw StateError('La sesión cambió; vuelve a abrir Social.');
    }
  }

  @override
  Future<void> sendRequest({
    required String requesterUid,
    required String targetUid,
    String message = '',
  }) async {
    _requireUid(requesterUid);
    final timestamp = _clock();
    final payload = privateChatRequestPendingPayload(
      requesterUid: requesterUid,
      targetUid: targetUid,
      message: message,
      timestamp: timestamp,
    );
    final reference = _database.ref(
      privateChatRequestPath(targetUid, requesterUid),
    );
    final result = await reference.runTransaction((current) {
      // Never overwrite a pending, accepted, or rejected request.
      if (current != null) return Transaction.abort();
      return Transaction.success(payload);
    }, applyLocally: false);
    _requireUid(requesterUid);
    if (!result.committed) {
      throw StateError('Ya existe una solicitud para este usuario.');
    }
  }

  @override
  Stream<List<PrivateChatRequest>> watchIncoming(String recipientUid) async* {
    _requireUid(recipientUid);
    await for (final event
        in _database.ref('social_test/chatRequests/$recipientUid').onValue) {
      _requireUid(recipientUid);
      final value = event.snapshot.value;
      if (value is! Map) {
        yield const [];
        continue;
      }
      final requests = <PrivateChatRequest>[];
      for (final child in value.values) {
        if (child is! Map) continue;
        try {
          final request = PrivateChatRequest.fromMap(
            Map<Object?, Object?>.from(child),
          );
          if (request.targetUid == recipientUid &&
              request.status == PrivateChatRequestStatus.pending) {
            requests.add(request);
          }
        } on FormatException {
          // Ignore malformed records; Firebase rules remain authoritative.
        }
      }
      requests.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      yield requests;
    }
  }

  @override
  Stream<PrivateChatRequest?> watchRequest({
    required String targetUid,
    required String requesterUid,
  }) async* {
    final currentUid = _auth.currentUser?.uid;
    if (currentUid != targetUid && currentUid != requesterUid) {
      throw StateError('No eres participante de esta solicitud.');
    }
    await for (final event in _database
        .ref(privateChatRequestPath(targetUid, requesterUid))
        .onValue) {
      _requireUid(currentUid!);
      final value = event.snapshot.value;
      if (value is! Map) {
        yield null;
        continue;
      }
      try {
        yield PrivateChatRequest.fromMap(Map<Object?, Object?>.from(value));
      } on FormatException {
        yield null;
      }
    }
  }

  @override
  Future<void> respond({
    required String recipientUid,
    required PrivateChatRequest request,
    required PrivateChatRequestStatus status,
  }) async {
    _requireUid(recipientUid);
    final patch = privateChatRequestResponsePatch(
      currentUid: recipientUid,
      targetUid: request.targetUid,
      requesterUid: request.requesterUid,
      nextStatus: status,
      timestamp: _clock(),
    );
    if (request.status != PrivateChatRequestStatus.pending) {
      throw StateError('Esta solicitud ya fue respondida.');
    }
    final reference = _database.ref(
      privateChatRequestPath(request.targetUid, request.requesterUid),
    );
    final result = await reference.runTransaction((current) {
      if (current is! Map) return Transaction.abort();
      final currentMap = Map<Object?, Object?>.from(current);
      try {
        final latest = PrivateChatRequest.fromMap(currentMap);
        if (latest.status != PrivateChatRequestStatus.pending ||
            latest.requesterUid != request.requesterUid ||
            latest.targetUid != request.targetUid ||
            latest.createdAt != request.createdAt) {
          return Transaction.abort();
        }
      } on FormatException {
        return Transaction.abort();
      }
      return Transaction.success({...currentMap, ...patch});
    }, applyLocally: false);
    _requireUid(recipientUid);
    if (!result.committed) {
      throw StateError('La solicitud cambió o ya fue respondida.');
    }
  }
}
