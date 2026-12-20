import 'dart:convert';

import 'package:http/http.dart' as http;

/// Short-lived Stream credentials issued by the Sara Staging Worker.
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

/// Exchanges the current Firebase ID token for a Stream user token.
///
/// The Stream API secret is never present in Flutter. This client is pinned
/// to the Staging Worker so a build cannot accidentally send Firebase tokens
/// to the Production Worker.
class StreamChatSessionService {
  StreamChatSessionService({
    required Future<String> Function() tokenProvider,
    Uri? baseUri,
    http.Client? client,
  })  : _tokenProvider = tokenProvider,
        _baseUri = baseUri ?? Uri.parse(_configuredBaseUrl),
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  static const String _configuredBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  static const String _stagingHost =
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  final Future<String> Function() _tokenProvider;
  final Uri _baseUri;
  final http.Client _client;
  final bool _ownsClient;

  Future<StreamChatSession> createSession({required String expectedUserId}) async {
    if (expectedUserId.trim().isEmpty) {
      throw StateError('No hay un usuario Firebase autenticado.');
    }
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != _stagingHost ||
        _baseUri.port != 443 ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.query.isNotEmpty ||
        _baseUri.fragment.isNotEmpty) {
      throw StateError('Stream solo está habilitado en el Worker HTTPS de Staging.');
    }

    final firebaseToken = await _tokenProvider();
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
    if (userId != expectedUserId) {
      throw const FormatException('El UID de Stream no coincide con la sesión Firebase.');
    }

    return StreamChatSession(
      apiKey: apiKey,
      token: token,
      userId: userId,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt.toInt()),
    );
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
