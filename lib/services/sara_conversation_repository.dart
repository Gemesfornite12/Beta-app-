import 'package:cloud_firestore/cloud_firestore.dart';

class SaraConversation {
  const SaraConversation({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.preview = '',
  });

  final String id;
  final String title;
  final DateTime updatedAt;
  final String preview;

  factory SaraConversation.fromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    final timestamp = data['updatedAt'];
    return SaraConversation(
      id: document.id,
      title: data['title'] is String && (data['title'] as String).trim().isNotEmpty
          ? (data['title'] as String).trim()
          : 'Nueva conversación',
      updatedAt: timestamp is Timestamp ? timestamp.toDate() : DateTime.fromMillisecondsSinceEpoch(0),
      preview: data['preview'] is String ? data['preview'] as String : '',
    );
  }
}

/// Firestore data is always scoped beneath users/{Firebase UID}; callers cannot
/// provide another user's path. Security rules must enforce the same UID check.
class SaraConversationRepository {
  SaraConversationRepository({
    FirebaseFirestore? firestore,
    required String uid,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _uid = uid;

  final FirebaseFirestore _firestore;
  final String _uid;

  CollectionReference<Map<String, dynamic>> get _conversations =>
      _firestore.collection('users').doc(_uid).collection('sara_conversations');

  Stream<List<SaraConversation>> watchConversations() => _conversations
      .orderBy('updatedAt', descending: true)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(SaraConversation.fromDocument).toList());

  Stream<List<Map<String, dynamic>>> watchMessages(String conversationId) =>
      _conversations
          .doc(conversationId)
          .collection('messages')
          .orderBy('createdAt')
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) {
                final data = doc.data();
                return <String, dynamic>{
                  'id': doc.id,
                  'role': data['role'] is String ? data['role'] : 'assistant',
                  'text': data['text'] is String ? data['text'] : '',
                  'sources': data['sources'] is List ? data['sources'] : const [],
                  'createdAt': data['createdAt'],
                };
              }).toList());

  Future<String> createConversation({String title = 'Nueva conversación'}) async {
    final now = FieldValue.serverTimestamp();
    final document = await _conversations.add({
      'title': _normalizeTitle(title),
      'preview': '',
      'createdAt': now,
      'updatedAt': now,
    });
    return document.id;
  }

  Future<String?> getWorkerConversationId(String conversationId) async {
    final snapshot = await _conversations.doc(conversationId).get();
    final value = snapshot.data()?['workerConversationId'];
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  Future<void> setWorkerConversationId(String conversationId, String workerId) async {
    await _conversations.doc(conversationId).update({
      'workerConversationId': workerId,
    });
  }

  Future<void> renameConversation(String conversationId, String title) async {
    final normalized = _normalizeTitle(title);
    if (normalized.isEmpty) throw ArgumentError('El título no puede estar vacío.');
    await _conversations.doc(conversationId).update({
      'title': normalized,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> addMessage({
    required String conversationId,
    required String role,
    required String text,
    List<Map<String, dynamic>> sources = const [],
  }) async {
    if (role != 'user' && role != 'assistant') {
      throw ArgumentError.value(role, 'role');
    }
    final conversation = _conversations.doc(conversationId);
    final batch = _firestore.batch();
    final message = conversation.collection('messages').doc();
    batch.set(message, {
      'role': role,
      'text': text,
      'sources': sources.take(5).map((source) => {
        if (source['title'] is String) 'title': (source['title'] as String).substring(0, (source['title'] as String).length > 300 ? 300 : (source['title'] as String).length),
        if (source['url'] is String) 'url': source['url'],
      }).toList(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(conversation, {
      'preview': text.length > 180 ? text.substring(0, 180) : text,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> deleteConversation(String conversationId) async {
    final conversation = _conversations.doc(conversationId);
    // Firestore does not cascade-delete subcollections. Delete messages in
    // bounded batches before deleting the parent document.
    while (true) {
      final page = await conversation.collection('messages').limit(400).get();
      if (page.docs.isEmpty) break;
      final batch = _firestore.batch();
      for (final message in page.docs) {
        batch.delete(message.reference);
      }
      await batch.commit();
      if (page.docs.length < 400) break;
    }
    await conversation.delete();
  }

  static String _normalizeTitle(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'\\s+'), ' ');
    return normalized.length > 80 ? normalized.substring(0, 80) : normalized;
  }
}
