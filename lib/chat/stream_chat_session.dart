import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class StreamChatSession {
  const StreamChatSession({
    required this.apiKey,
    required this.token,
    required this.userId,
    required this.expiresAt,
  });

  final String apiKey;
  final String token;
  final String userId;
  final DateTime expiresAt;
}

/// Exchanges a Firebase ID token for a short-lived Stream user token.
/// The Stream secret never leaves the Sara Staging Worker.
class StreamChatSessionService {
  StreamChatSessionService({
    FirebaseAuth? auth,
    Future<String> Function(String uid)? tokenProvider,
    Uri? baseUri,
    http.Client? client,
  })  : _auth = auth,
        _tokenProvider = tokenProvider,
        _baseUri = baseUri ?? Uri.parse(_configuredBaseUrl),
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  static const String _configuredBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue:
        'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  static const String _stagingHost =
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  final FirebaseAuth? _auth;
  final Future<String> Function(String uid)? _tokenProvider;
  final Uri _baseUri;
  final http.Client _client;
  final bool _ownsClient;

  Future<StreamChatSession> createSession({
    required String expectedUserId,
  }) async {
    final uid = expectedUserId.trim();
    if (uid.isEmpty) throw StateError('No hay un usuario Firebase autenticado.');
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != _stagingHost ||
        _baseUri.port != 443 ||
        (_baseUri.path.isNotEmpty && _baseUri.path != '/') ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.query.isNotEmpty ||
        _baseUri.fragment.isNotEmpty) {
      throw StateError('Stream solo está habilitado en el Worker HTTPS de Staging.');
    }

    final firebaseToken = await _firebaseToken(uid);
    if (firebaseToken.trim().isEmpty) {
      throw StateError('No se pudo validar la sesión Firebase.');
    }

    final response = await _client.post(
      _baseUri.resolve('/v1/stream/token'),
      headers: {
        'accept': 'application/json',
        'authorization': 'Bearer $firebaseToken',
      },
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Respuesta inválida del servidor Stream.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'stream_request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }

    final apiKey = decoded['api_key'];
    final token = decoded['token'];
    final user = decoded['user'];
    final expiresAt = decoded['expiresAt'];
    if (apiKey is! String ||
        apiKey.isEmpty ||
        token is! String ||
        token.isEmpty ||
        user is! Map ||
        user['id'] is! String ||
        expiresAt is! num) {
      throw const FormatException('El servidor devolvió una sesión Stream incompleta.');
    }
    final userId = user['id'] as String;
    if (userId != uid) {
      throw const FormatException('El UID de Stream no coincide con la sesión Firebase.');
    }
    final expiry = DateTime.fromMillisecondsSinceEpoch(expiresAt.toInt());
    if (!expiry.isAfter(DateTime.now().add(const Duration(seconds: 15)))) {
      throw const FormatException('El token Stream ya está vencido o por vencer.');
    }

    return StreamChatSession(
      apiKey: apiKey,
      token: token,
      userId: userId,
      expiresAt: expiry,
    );
  }

  Future<String> _firebaseToken(String uid) async {
    final provider = _tokenProvider;
    if (provider != null) return provider(uid);
    final user = (_auth ?? FirebaseAuth.instance).currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('La sesión Firebase cambió; vuelve a iniciar sesión.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo obtener el token de Firebase.');
    }
    return token;
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
