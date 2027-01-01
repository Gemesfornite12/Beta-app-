import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:stream_agents_ui/stream_agents_ui.dart';

/// Stream Agents client authenticated by the same Firebase UID as Sara.
/// Stream secrets remain in the Sara Worker; only short-lived user tokens
/// are returned to this Flutter client.
class OmniStudioStreamAgentsClient {
  OmniStudioStreamAgentsClient({
    FirebaseAuth? auth,
    http.Client? httpClient,
    Uri? workerBaseUri,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _workerBaseUri = workerBaseUri ?? Uri.parse(_defaultWorkerUrl);

  static const _defaultWorkerUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue:
        'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  static const _stagingHost =
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  final FirebaseAuth _auth;
  final http.Client _http;
  final bool _ownsHttp;
  final Uri _workerBaseUri;
  StreamAgents? _agents;
  String? _uid;
  String? _apiKey;

  StreamAgents get agents {
    final value = _agents;
    if (value == null) {
      throw StateError('Primero conecta la sesión de Stream Agents.');
    }
    return value;
  }

  Future<void> connect({required String firebaseUid, String? displayName}) async {
    final uid = firebaseUid.trim();
    if (uid.isEmpty) throw StateError('No hay un UID Firebase válido.');
    if (_workerBaseUri.scheme != 'https' ||
        _workerBaseUri.host != _stagingHost ||
        _workerBaseUri.port != 443 ||
        _workerBaseUri.path.isNotEmpty && _workerBaseUri.path != '/' ||
        _workerBaseUri.userInfo.isNotEmpty ||
        _workerBaseUri.hasQuery ||
        _workerBaseUri.hasFragment) {
      throw StateError('Stream Agents solo está habilitado en Sara Staging.');
    }
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('La sesión Firebase no coincide con el usuario de Sara.');
    }

    final firstToken = await _fetchStreamToken(uid);
    _apiKey = firstToken.apiKey;
    _uid = uid;
    final client = StreamAgents(apiKey: firstToken.apiKey);
    client.setUser(
      StreamUser(id: uid, name: displayName?.trim().isNotEmpty == true
          ? displayName!.trim()
          : uid),
      token: () async {
        final current = _auth.currentUser;
        if (current == null || current.uid != uid) {
          throw StateError('La sesión Firebase cambió; vuelve a iniciar sesión.');
        }
        final refreshed = await _fetchStreamToken(uid);
        if (refreshed.apiKey != _apiKey || refreshed.userId != uid) {
          throw const FormatException('La identidad de Stream no coincide con Firebase.');
        }
        return refreshed.token;
      },
    );
    _agents = client;
  }

  Future<_StreamToken> _fetchStreamToken(String uid) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('Inicia sesión con Firebase para conectar Stream.');
    }
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Firebase no entregó un token de identidad.');
    }
    final response = await _http.post(
      _workerBaseUri.resolve('/v1/stream/token'),
      headers: {
        'accept': 'application/json',
        'authorization': 'Bearer $idToken',
      },
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Respuesta inválida del Worker de Sara.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] : 'stream_token_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    final apiKey = decoded['api_key'];
    final token = decoded['token'];
    final userData = decoded['user'];
    if (apiKey is! String || apiKey.isEmpty ||
        token is! String || token.isEmpty ||
        userData is! Map || userData['id'] != uid) {
      throw const FormatException('El Worker devolvió una identidad Stream incompleta.');
    }
    return _StreamToken(apiKey: apiKey, token: token, userId: uid);
  }

  void dispose() {
    _agents?.clearUser();
    _agents = null;
    _uid = null;
    _apiKey = null;
    if (_ownsHttp) _http.close();
  }
}

class _StreamToken {
  const _StreamToken({
    required this.apiKey,
    required this.token,
    required this.userId,
  });
  final String apiKey;
  final String token;
  final String userId;
}
