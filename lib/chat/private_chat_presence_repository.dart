import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import 'chat_repository.dart';
import 'group_chat.dart';

abstract interface class PrivateChatPresenceRepository {
  Stream<Map<String, ChatPresence>> watchPresence({required String uid, required String conversationId});
  Future<void> setOnline({required String uid, required String conversationId});
  Future<void> setOffline({required String uid, required String conversationId});
}

class FirebasePrivateChatPresenceRepository implements PrivateChatPresenceRepository {
  FirebasePrivateChatPresenceRepository({FirebaseAuth? auth, FirebaseDatabase? database})
      : _auth = auth ?? FirebaseAuth.instance,
        _database = database ?? FirebaseDatabase.instanceFor(app: (auth ?? FirebaseAuth.instance).app, databaseURL: omniRealtimeDatabaseUrl);
  final FirebaseAuth _auth;
  final FirebaseDatabase _database;

  void _requireUid(String uid) {
    if (uid.trim().isEmpty || _auth.currentUser?.uid != uid) throw StateError('La sesión cambió; vuelve a abrir el chat privado.');
  }

  @override
  Stream<Map<String, ChatPresence>> watchPresence({required String uid, required String conversationId}) async* {
    _requireUid(uid);
    await for (final event in _database.ref('privateChats/$conversationId/presence').onValue) {
      _requireUid(uid);
      final values = <String, ChatPresence>{};
      for (final child in event.snapshot.children) {
        if (child.key == null) continue;
        try { values[child.key!] = ChatPresence.fromMap(child.value); } on FormatException { }
      }
      yield values;
    }
  }

  @override
  Future<void> setOnline({required String uid, required String conversationId}) async {
    _requireUid(uid);
    final ref = _database.ref('privateChats/$conversationId/presence/$uid');
    await ref.onDisconnect().set({'online': false, 'lastSeen': ServerValue.timestamp});
    await ref.set({'online': true, 'lastSeen': ServerValue.timestamp});
    _requireUid(uid);
  }

  @override
  Future<void> setOffline({required String uid, required String conversationId}) async {
    if (_auth.currentUser?.uid != uid) return;
    await _database.ref('privateChats/$conversationId/presence/$uid').set({'online': false, 'lastSeen': ServerValue.timestamp});
  }
}
