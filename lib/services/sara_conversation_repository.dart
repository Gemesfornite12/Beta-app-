import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

const saraRealtimeDatabaseUrl =
    'https://omnistudio-caaf5-default-rtdb.firebaseio.com';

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
}

/// Sara history uses the existing owner-only /sara_chat_history/$uid rules.
/// Every record is append-only and carries the fields required by those rules.
abstract interface class SaraConversationStore {
  Stream<List<SaraConversation>> watchConversations();
  Stream<List<Map<String, dynamic>>> watchMessages(String conversationId);
  Future<String> createConversation({String title = 'Nueva conversación'});
  Future<String?> getWorkerConversationId(String conversationId);
  Future<void> setWorkerConversationId(String conversationId, String workerId);
  Future<void> renameConversation(String conversationId, String title);
  Future<void> addMessage({
    required String conversationId,
    required String role,
    required String text,
    List<Map<String, dynamic>> sources = const [],
  });
  Future<void> deleteConversation(String conversationId);
}

class SaraConversationRepository implements SaraConversationStore {
  SaraConversationRepository({
    FirebaseDatabase? database,
    required String uid,
    this.conversationIdPrefix = '',
  })  : _database = database ??
            FirebaseDatabase.instanceFor(
              app: Firebase.app(),
              databaseURL: saraRealtimeDatabaseUrl,
            ),
        _uid = uid;

  final FirebaseDatabase _database;
  final String _uid;
  final String conversationIdPrefix;

  DatabaseReference get _entries =>
      _database.ref('sara_chat_history').child(_uid);

  bool _ownsConversationId(String id) => conversationIdPrefix.isEmpty
      ? !id.startsWith('ai_test_')
      : id.startsWith(conversationIdPrefix);

  @override
  Stream<List<SaraConversation>> watchConversations() =>
      _entries.onValue.map((event) {
        final grouped = <String, List<_SaraHistoryEntry>>{};
        for (final child in event.snapshot.children) {
          final entry = _SaraHistoryEntry.fromSnapshot(child);
          if (entry.conversationId.isEmpty ||
              !_ownsConversationId(entry.conversationId)) continue;
          grouped.putIfAbsent(entry.conversationId, () => []).add(entry);
        }

        final conversations = <SaraConversation>[];
        for (final group in grouped.entries) {
          final entries = group.value
            ..sort((a, b) {
              final byTime = a.createdAt.compareTo(b.createdAt);
              return byTime != 0 ? byTime : a.id.compareTo(b.id);
            });
          final messages =
              entries.where((entry) => entry.kind == 'message').toList();
          final titleEvents =
              entries.where((entry) => entry.kind == 'title' ||
                  entry.kind == 'conversation').toList();
          final title = titleEvents.isEmpty
              ? 'Nueva conversación'
              : titleEvents.last.title;
          final latest = entries.isEmpty ? 0 : entries.last.createdAt;
          final preview = messages.isEmpty ? '' : messages.last.text;
          conversations.add(SaraConversation(
            id: group.key,
            title: title.isEmpty ? 'Nueva conversación' : title,
            updatedAt: DateTime.fromMillisecondsSinceEpoch(latest),
            preview: preview,
          ));
        }
        conversations.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return conversations;
      });

  @override
  Stream<List<Map<String, dynamic>>> watchMessages(String conversationId) =>
      _entries.onValue.map((event) {
        final messages = <Map<String, dynamic>>[];
        for (final child in event.snapshot.children) {
          final entry = _SaraHistoryEntry.fromSnapshot(child);
          if (entry.conversationId != conversationId ||
              !_ownsConversationId(entry.conversationId) ||
              entry.kind != 'message') {
            continue;
          }
          messages.add({
            'id': entry.id,
            'role': entry.role,
            'text': entry.text,
            'sources': entry.sources,
            'createdAt': entry.createdAt,
          });
        }
        messages.sort((a, b) {
          final byTime = _asInt(a['createdAt']).compareTo(_asInt(b['createdAt']));
          return byTime != 0
              ? byTime
              : (a['id'] as String).compareTo(b['id'] as String);
        });
        return messages;
      });

  @override
  Future<String> createConversation({
    String title = 'Nueva conversación',
  }) async {
    final rawId = _entries.push().key;
    if (rawId == null) {
      throw StateError('No se pudo crear el identificador del chat.');
    }
    final id = '$conversationIdPrefix$rawId';
    await _writeEvent(
      conversationId: id,
      kind: 'conversation',
      role: 'user',
      text: '',
      title: _normalizeTitle(title),
    );
    return id;
  }

  @override
  Future<String?> getWorkerConversationId(String conversationId) async {
    if (!_ownsConversationId(conversationId)) {
      throw ArgumentError.value(conversationId, 'conversationId');
    }
    final snapshot = await _entries.get();
    final events = snapshot.children
        .map(_SaraHistoryEntry.fromSnapshot)
        .where((entry) =>
            entry.conversationId == conversationId &&
            entry.conversationId.startsWith(conversationIdPrefix) &&
            entry.kind == 'worker' &&
            entry.workerConversationId.isNotEmpty)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return events.isEmpty ? null : events.last.workerConversationId;
  }

  @override
  Future<void> setWorkerConversationId(
    String conversationId,
    String workerId,
  ) async {
    await _writeEvent(
      conversationId: conversationId,
      kind: 'worker',
      role: 'assistant',
      text: '',
      workerConversationId: workerId,
    );
  }

  @override
  Future<void> renameConversation(
    String conversationId,
    String title,
  ) async {
    final normalized = _normalizeTitle(title);
    if (normalized.isEmpty) {
      throw ArgumentError('El título no puede estar vacío.');
    }
    await _writeEvent(
      conversationId: conversationId,
      kind: 'title',
      role: 'assistant',
      text: '',
      title: normalized,
    );
  }

  @override
  Future<void> addMessage({
    required String conversationId,
    required String role,
    required String text,
    List<Map<String, dynamic>> sources = const [],
  }) async {
    if (role != 'user' && role != 'assistant') {
      throw ArgumentError.value(role, 'role');
    }
    await _writeEvent(
      conversationId: conversationId,
      kind: 'message',
      role: role,
      text: _truncate(text, 4000),
      sources: sources.take(5).map((source) => {
        if (source['title'] is String)
          'title': _truncate(source['title'] as String, 300),
        if (source['url'] is String) 'url': source['url'],
      }).toList(),
    );
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    if (!_ownsConversationId(conversationId)) {
      throw ArgumentError.value(conversationId, 'conversationId');
    }
    final snapshot = await _entries.get();
    for (final child in snapshot.children) {
      final entry = _SaraHistoryEntry.fromSnapshot(child);
      if (entry.conversationId == conversationId &&
          entry.conversationId.startsWith(conversationIdPrefix)) {
        await _entries.child(entry.id).remove();
      }
    }
  }

  Future<void> _writeEvent({
    required String conversationId,
    required String kind,
    required String role,
    required String text,
    String title = '',
    String workerConversationId = '',
    List<Map<String, dynamic>> sources = const [],
  }) async {
    if (!_ownsConversationId(conversationId)) {
      throw ArgumentError.value(conversationId, 'conversationId');
    }
    final reference = _entries.push();
    if (reference.key == null) {
      throw StateError('No se pudo crear el registro del historial.');
    }
    await reference.set({
      'uid': _uid,
      'role': role,
      'text': text,
      'createdAt': ServerValue.timestamp,
      'conversationId': conversationId,
      'kind': kind,
      if (title.isNotEmpty) 'title': title,
      if (workerConversationId.isNotEmpty)
        'workerConversationId': workerConversationId,
      if (sources.isNotEmpty) 'sources': sources,
    });
  }

  static String _normalizeTitle(String value) =>
      _truncate(value.trim().replaceAll(RegExp(r'\s+'), ' '), 80);

  static String _truncate(String value, int max) =>
      value.length > max ? value.substring(0, max) : value;
}

class _SaraHistoryEntry {
  const _SaraHistoryEntry({
    required this.id,
    required this.conversationId,
    required this.kind,
    required this.role,
    required this.text,
    required this.createdAt,
    required this.title,
    required this.workerConversationId,
    required this.sources,
  });

  final String id;
  final String conversationId;
  final String kind;
  final String role;
  final String text;
  final int createdAt;
  final String title;
  final String workerConversationId;
  final List<dynamic> sources;

  factory _SaraHistoryEntry.fromSnapshot(DataSnapshot snapshot) {
    final data = _asStringMap(snapshot.value);
    return _SaraHistoryEntry(
      id: snapshot.key ?? '',
      conversationId: _asString(data['conversationId']),
      kind: _asString(data['kind']),
      role: _asString(data['role']),
      text: _asString(data['text']),
      createdAt: _asInt(data['createdAt']),
      title: _asString(data['title']),
      workerConversationId: _asString(data['workerConversationId']),
      sources: data['sources'] is List ? data['sources'] as List : const [],
    );
  }
}

Map<String, dynamic> _asStringMap(Object? value) {
  if (value is! Map) return <String, dynamic>{};
  return value.map((key, value) => MapEntry(key.toString(), value));
}

String _asString(Object? value) => value is String ? value : '';

int _asInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
