import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:http/http.dart' as http;

import '../chat/chat_repository.dart' show omniRealtimeDatabaseUrl;

const saraRasaBaseUrl = 'https://rasaserveria.onrender.com/';

class SaraMessage {
  const SaraMessage({
    required this.id,
    required this.uid,
    required this.role,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String uid;
  final String role;
  final String text;
  final int createdAt;

  bool get isUser => role == 'user';
}

abstract interface class SaraConversationRepository {
  Stream<List<SaraMessage>> watchHistory(String uid);
  Future<void> sendMessage(String uid, String text);
}

abstract interface class SaraIdentityProvider {
  String? get currentUid;
  Future<String?> idTokenFor(String uid);
}

abstract interface class SaraHistoryStore {
  Stream<List<SaraMessage>> watchHistory(String uid);
  Future<void> append({
    required String uid,
    required String role,
    required String text,
  });
}

abstract interface class SaraAssistantClient {
  Future<String> reply({required String idToken, required String userText});
}

class SaraAuthenticationException implements Exception {
  const SaraAuthenticationException();
}

class SaraServiceException implements Exception {
  const SaraServiceException(this.statusCode);

  final int statusCode;
}

class FirebaseSaraIdentityProvider implements SaraIdentityProvider {
  FirebaseSaraIdentityProvider({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  @override
  String? get currentUid => _auth.currentUser?.uid;

  @override
  Future<String?> idTokenFor(String uid) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) throw const SaraAuthenticationException();
    return user.getIdToken();
  }
}

/// Firebase history matches Kotlin's `sara_chat_history/{uid}/{messageId}` schema.
class FirebaseSaraHistoryStore implements SaraHistoryStore {
  FirebaseSaraHistoryStore({
    required FirebaseAuth auth,
    FirebaseDatabase? database,
  })  : _auth = auth,
        _database = database ??
            FirebaseDatabase.instanceFor(
              app: auth.app,
              databaseURL: omniRealtimeDatabaseUrl,
            );

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;

  void _requireOwner(String uid) {
    if (uid.isEmpty || _auth.currentUser?.uid != uid) {
      throw const SaraAuthenticationException();
    }
  }

  @override
  Stream<List<SaraMessage>> watchHistory(String uid) {
    _requireOwner(uid);
    return _database
        .ref('sara_chat_history/$uid')
        .orderByChild('createdAt')
        .onValue
        .map((event) {
      final messages = <SaraMessage>[];
      for (final child in event.snapshot.children) {
        final value = child.value;
        if (value is! Map) continue;
        final map = Map<Object?, Object?>.from(value);
        if (map['uid'] != uid) continue;
        final role = map['role'];
        final text = map['text'];
        if (role is! String || text is! String || text.isEmpty) continue;
        final rawTimestamp = map['createdAt'];
        final timestamp = rawTimestamp is num ? rawTimestamp.toInt() : 0;
        messages.add(SaraMessage(
          id: child.key ?? '',
          uid: uid,
          role: role,
          text: text,
          createdAt: timestamp,
        ));
      }
      messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return messages;
    });
  }

  @override
  Future<void> append({
    required String uid,
    required String role,
    required String text,
  }) async {
    _requireOwner(uid);
    if (role != 'user' && role != 'assistant') {
      throw ArgumentError.value(role, 'role', 'Unsupported Sara message role.');
    }
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;
    final reference = _database.ref('sara_chat_history/$uid').push();
    await reference.set({
      'uid': uid,
      'role': role,
      'text': cleanText,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
}

/// Calls the existing authenticated Rasa gateway; Felo remains a server-side fallback.
class HttpSaraAssistantClient implements SaraAssistantClient {
  HttpSaraAssistantClient({http.Client? client, Uri? baseUri})
      : _client = client ?? http.Client(),
        _baseUri = baseUri ?? Uri.parse(saraRasaBaseUrl);

  final http.Client _client;
  final Uri _baseUri;

  static const _requestTimeout = Duration(seconds: 240);
  static const _systemPrompt =
      'Eres el Asistente de OmniStudio (Rasa + Cloudflare + Groq AI + DuckDuckGo Search). '
      'Detecta automáticamente el idioma del mensaje y responde en ese mismo idioma, con claridad y brevedad. '
      'No afirmes haber ejecutado acciones, accedido a cuentas, buscado en internet ni usado herramientas. '
      'Si te piden una acción que no está disponible en esta conversación, explícalo con honestidad. '
      'No inventes datos ni ejecutes acciones. La aplicación solo guarda notas personales después de que '
      'el usuario confirme; nunca digas que algo quedó guardado antes de esa confirmación.';

  Future<http.Response> _postJson({
    required String path,
    required String idToken,
    required Map<String, Object?> body,
  }) =>
      _client
          .post(
            _baseUri.resolve(path),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_requestTimeout);

  Map<String, Object?> _decodeObject(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const SaraAuthenticationException();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SaraServiceException(response.statusCode);
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw const FormatException('Invalid assistant response.');
    return Map<String, Object?>.from(decoded);
  }

  List<Object?> _decodeList(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const SaraAuthenticationException();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SaraServiceException(response.statusCode);
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) throw const FormatException('Invalid Rasa response.');
    return decoded;
  }

  @override
  Future<String> reply({required String idToken, required String userText}) async {
    final response = await _postJson(
      path: 'webhooks/rest/webhook',
      idToken: idToken,
      body: {'message': userText},
    );
    final replies = _decodeList(response);
    final rasaText = replies
        .whereType<Map>()
        .map((reply) => reply['text'])
        .whereType<String>()
        .map((text) => text.trim())
        .where((text) => text.isNotEmpty)
        .join('\n');
    final needsFeloFallback = replies.whereType<Map>().any((reply) {
      final custom = reply['custom'];
      if (custom is! Map) return false;
      final marker = custom['sara_fallback'];
      return marker == true || marker == 'true';
    });

    if (!needsFeloFallback) {
      return rasaText.isNotEmpty
          ? rasaText
          : 'Sara no devolvió una respuesta de texto. Inténtalo de nuevo.';
    }

    try {
      final fallbackResponse = await _postJson(
        path: 'api/felo/llm',
        idToken: idToken,
        body: {
          'protocol': 'chat/completions',
          'model': 'gpt-5.6-luna',
          'max_tokens': 1000,
          'messages': [
            {'role': 'system', 'content': _systemPrompt},
            {'role': 'user', 'content': userText},
          ],
        },
      );
      final fallback = _decodeObject(fallbackResponse);
      final choices = fallback['choices'];
      if (choices is List && choices.isNotEmpty && choices.first is Map) {
        final message = (choices.first as Map)['message'];
        if (message is Map && message['content'] is String) {
          final text = (message['content'] as String).trim();
          if (text.isNotEmpty) return text;
        }
      }
    } on SaraAuthenticationException {
      rethrow;
    } catch (_) {
      // Match the native flow: if Felo is unavailable, retain Rasa's answer.
    }
    return rasaText.isNotEmpty
        ? rasaText
        : 'Sara no está disponible ahora. Inténtalo de nuevo en unos momentos.';
  }
}

class SaraRepository implements SaraConversationRepository {
  SaraRepository({
    required SaraIdentityProvider identityProvider,
    required SaraHistoryStore historyStore,
    required SaraAssistantClient assistantClient,
  })  : _identityProvider = identityProvider,
        _historyStore = historyStore,
        _assistantClient = assistantClient;

  factory SaraRepository.firebase({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
    http.Client? httpClient,
  }) {
    final resolvedAuth = auth ?? FirebaseAuth.instance;
    return SaraRepository(
      identityProvider: FirebaseSaraIdentityProvider(auth: resolvedAuth),
      historyStore: FirebaseSaraHistoryStore(
        auth: resolvedAuth,
        database: database,
      ),
      assistantClient: HttpSaraAssistantClient(client: httpClient),
    );
  }

  final SaraIdentityProvider _identityProvider;
  final SaraHistoryStore _historyStore;
  final SaraAssistantClient _assistantClient;

  @override
  Stream<List<SaraMessage>> watchHistory(String uid) =>
      _historyStore.watchHistory(uid);

  @override
  Future<void> sendMessage(String uid, String text) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;
    if (_identityProvider.currentUid != uid) {
      throw const SaraAuthenticationException();
    }
    final idToken = await _identityProvider.idTokenFor(uid);
    if (idToken == null || idToken.isEmpty) {
      throw const SaraAuthenticationException();
    }

    await _historyStore.append(uid: uid, role: 'user', text: cleanText);
    String answer;
    try {
      answer = await _assistantClient.reply(
        idToken: idToken,
        userText: cleanText,
      );
    } on SaraAuthenticationException {
      answer = 'Tu sesión no pudo validarse. Vuelve a iniciar sesión e inténtalo de nuevo.';
    } catch (_) {
      answer = 'No se pudo conectar con Sara. Comprueba tu conexión e inténtalo de nuevo.';
    }
    await _historyStore.append(uid: uid, role: 'assistant', text: answer);
  }
}
