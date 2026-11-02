import 'package:firebase_database/firebase_database.dart';

class SaraConversation {
  const SaraConversation({required this.id, required this.title, required this.updatedAt, this.preview = ''});
  final String id;
  final String title;
  final DateTime updatedAt;
  final String preview;

  factory SaraConversation.fromSnapshot(DataSnapshot snapshot) {
    final data = _asStringMap(snapshot.value);
    final rawTitle = data['title'];
    return SaraConversation(
      id: snapshot.key ?? '',
      title: rawTitle is String && rawTitle.trim().isNotEmpty ? rawTitle.trim() : 'Nueva conversación',
      updatedAt: DateTime.fromMillisecondsSinceEpoch(_asInt(data['updatedAt'])),
      preview: data['preview'] is String ? data['preview'] as String : '',
    );
  }
}

/// Sara history is stored in Realtime Database under the authenticated UID.
class SaraConversationRepository {
const saraRealtimeDatabaseUrl =
    'https://omnistudio-caaf5-default-rtdb.firebaseio.com';

class SaraConversationRepository {
  SaraConversationRepository({FirebaseDatabase? database, required String uid})
      : _database = database ??
            FirebaseDatabase.instanceFor(databaseURL: saraRealtimeDatabaseUrl),
        _uid = uid;
  final FirebaseDatabase _database;
  final String _uid;
  DatabaseReference get _conversations => _database.ref('sara_conversations').child(_uid);

  Stream<List<SaraConversation>> watchConversations() => _conversations.onValue.map((event) {
    final value = event.snapshot.value;
    if (value is! Map) return <SaraConversation>[];
    final items = <SaraConversation>[];
    for (final entry in value.entries) {
      if (entry.value is Map) {
        items.add(SaraConversation.fromSnapshot(event.snapshot.child(entry.key.toString())));
      }
    }
    items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return items;
  });

  Stream<List<Map<String, dynamic>>> watchMessages(String conversationId) =>
      _conversations.child(conversationId).child('messages').onValue.map((event) {
    final value = event.snapshot.value;
    if (value is! Map) return <Map<String, dynamic>>[];
    final messages = <Map<String, dynamic>>[];
    for (final entry in value.entries) {
      if (entry.value is! Map) continue;
      final data = _asStringMap(entry.value);
      messages.add({'id': entry.key.toString(), 'role': data['role'] is String ? data['role'] : 'assistant',
        'text': data['text'] is String ? data['text'] : '', 'sources': data['sources'] is List ? data['sources'] : const [],
        'createdAt': data['createdAt']});
    }
    messages.sort((a, b) => _asInt(a['createdAt']).compareTo(_asInt(b['createdAt'])));
    return messages;
  });

  Future<String> createConversation({String title = 'Nueva conversación'}) async {
    final reference = _conversations.push();
    final id = reference.key;
    if (id == null) throw StateError('No se pudo crear el identificador del chat.');
    await reference.set({'title': _normalizeTitle(title), 'preview': '',
      'createdAt': ServerValue.timestamp, 'updatedAt': ServerValue.timestamp});
    return id;
  }

  Future<String?> getWorkerConversationId(String conversationId) async {
    final snapshot = await _conversations.child(conversationId).child('workerConversationId').get();
    final value = snapshot.value;
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  Future<void> setWorkerConversationId(String conversationId, String workerId) async =>
      _conversations.child(conversationId).update({'workerConversationId': workerId});

  Future<void> renameConversation(String conversationId, String title) async {
    final normalized = _normalizeTitle(title);
    if (normalized.isEmpty) throw ArgumentError('El título no puede estar vacío.');
    await _conversations.child(conversationId).update({'title': normalized, 'updatedAt': ServerValue.timestamp});
  }

  Future<void> addMessage({required String conversationId, required String role, required String text,
    List<Map<String, dynamic>> sources = const []}) async {
    if (role != 'user' && role != 'assistant') throw ArgumentError.value(role, 'role');
    final message = _conversations.child(conversationId).child('messages').push();
    final messageId = message.key;
    if (messageId == null) throw StateError('No se pudo crear el mensaje.');
    final safeSources = sources.take(5).map((source) => {
      if (source['title'] is String) 'title': _truncate(source['title'] as String, 300),
      if (source['url'] is String) 'url': source['url'],
    }).toList();
    final now = ServerValue.timestamp;
    await _database.ref().update({
      'sara_conversations/' + _uid + '/' + conversationId + '/messages/' + messageId: {
        'role': role, 'text': _truncate(text, 30000), 'sources': safeSources, 'createdAt': now},
      'sara_conversations/' + _uid + '/' + conversationId + '/preview': _truncate(text, 180),
      'sara_conversations/' + _uid + '/' + conversationId + '/updatedAt': now,
    });
  }

  Future<void> deleteConversation(String conversationId) async => _conversations.child(conversationId).remove();
  static String _normalizeTitle(String value) => _truncate(value.trim().replaceAll(RegExp(r'\s+'), ' '), 80);
  static String _truncate(String value, int max) => value.length > max ? value.substring(0, max) : value;
}

Map<String, dynamic> _asStringMap(Object? value) {
  if (value is! Map) return <String, dynamic>{};
  return value.map((key, value) => MapEntry(key.toString(), value));
}
int _asInt(Object? value) => value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;