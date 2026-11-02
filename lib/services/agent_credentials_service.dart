import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../auth/auth_gateway.dart';

class AgentCredential {
  const AgentCredential({required this.id, required this.label, required this.origin, required this.createdAt});
  final String id;
  final String label;
  final String origin;
  final String createdAt;

  factory AgentCredential.fromJson(Map<String, dynamic> json) => AgentCredential(
        id: json['id'] as String,
        label: json['label'] as String,
        origin: json['origin'] as String,
        createdAt: json['created_at'] as String,
      );
}

class AgentCredentialService {
  AgentCredentialService({required AuthGateway authGateway, http.Client? client, this.baseUrl = const String.fromEnvironment(
    'AI_AGENT_BASE_URL', defaultValue: 'https://ai-agent-ultimate.gonzalez24029.workers.dev',
  )}) : _authGateway = authGateway, _client = client ?? http.Client();

  final AuthGateway _authGateway;
  final http.Client _client;
  final String baseUrl;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  Timer? _reconnectTimer;
  bool _closed = false;
  int _reconnectAttempt = 0;

  Stream<void> get changes => _changes.stream;

  Future<String> _token() async {
    final token = await _authGateway.getIdToken();
    if (token == null || token.isEmpty) throw const HttpException('La sesión expiró. Inicia sesión nuevamente.');
    return token;
  }

  Uri _uri(String path) => Uri.parse(baseUrl).replace(path: path);

  Future<List<AgentCredential>> list() async {
    final token = await _token();
    final response = await _client.get(_uri('/v1/credentials'), headers: {'authorization': 'Bearer $token'}).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) throw const HttpException('Tu sesión no fue aceptada.');
    if (response.statusCode < 200 || response.statusCode >= 300) throw const HttpException('No se pudieron cargar las credenciales.');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final rows = body['credentials'];
    if (rows is! List) return const [];
    return rows.whereType<Map<String, dynamic>>().map(AgentCredential.fromJson).toList(growable: false);
  }

  Future<void> create({required String label, required String websiteUrl, required String username, required String password}) async {
    final token = await _token();
    final response = await _client.post(_uri('/v1/credentials'), headers: {
      'authorization': 'Bearer $token', 'content-type': 'application/json',
    }, body: jsonEncode({'label': label.trim(), 'website_url': websiteUrl.trim(), 'username': username.trim(), 'password': password})).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) throw const HttpException('Tu sesión no fue aceptada.');
    if (response.statusCode < 200 || response.statusCode >= 300) throw const HttpException('No se pudo guardar la credencial. Verifica los datos.');
  }

  /// Requests a short-lived, request-bound approval token after the UI has
  /// displayed the exact API operation and the user has confirmed it.
  Future<String> prepareApi({
    required String credentialId,
    required String url,
    required String method,
    required String authScheme,
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final token = await _token();
    final payload = <String, dynamic>{
      'url': url,
      'method': method,
      'auth_scheme': authScheme,
      'headers': headers,
      if (body != null && body.isNotEmpty) 'body': body,
    };
    final response = await _client.post(
      _uri('/v1/credentials/$credentialId/api/prepare'),
      headers: {
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
        'cache-control': 'no-store',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) throw const HttpException('Tu sesión no fue aceptada.');
    if (response.statusCode == 403) throw const HttpException('La solicitud no coincide con la credencial guardada.');
    if (response.statusCode != 201) throw const HttpException('No se pudo preparar la autorización de la API.');
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['approval_id'] is! String) {
      throw const HttpException('El servidor no devolvió una autorización válida.');
    }
    return decoded['approval_id'] as String;
  }

  Future<Map<String, dynamic>> executeApi({
    required String credentialId,
    required String url,
    required String method,
    required String authScheme,
    required String approvalId,
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final token = await _token();
    final payload = <String, dynamic>{
      'url': url,
      'method': method,
      'auth_scheme': authScheme,
      'headers': headers,
      'approval_id': approvalId,
      if (body != null && body.isNotEmpty) 'body': body,
    };
    final response = await _client.post(
      _uri('/v1/credentials/$credentialId/api'),
      headers: {
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
        'cache-control': 'no-store',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 45));
    if (response.statusCode == 401) throw const HttpException('Tu sesión no fue aceptada.');
    if (response.statusCode == 403) throw const HttpException('La solicitud no fue autorizada o el dominio no coincide con la credencial.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const HttpException('No se pudo ejecutar la solicitud API. Revisa el dominio, método y permisos.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw const HttpException('La respuesta del servicio no es válida.');
    return decoded;
  }

  Future<void> delete(String id) async {
    final token = await _token();
    final response = await _client.delete(_uri('/v1/credentials/$id'), headers: {'authorization': 'Bearer $token'}).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) throw const HttpException('Tu sesión no fue aceptada.');
    if (response.statusCode < 200 || response.statusCode >= 300) throw const HttpException('No se pudo eliminar la credencial del servidor.');
  }

  Future<void> connectRealtime() async {
    _closed = false;
    await _openRealtime();
  }

  Future<void> _openRealtime() async {
    if (_closed) return;
    try {
      final token = await _token();
      final eventsUri = _uri('/v1/credentials/events').replace(scheme: Uri.parse(baseUrl).scheme == 'https' ? 'wss' : 'ws');
      _socket = await WebSocket.connect(eventsUri.toString(), headers: {'authorization': 'Bearer $token'}).timeout(const Duration(seconds: 15));
      _reconnectAttempt = 0;
      _socketSubscription = _socket!.listen((dynamic message) {
        try {
          final event = jsonDecode(message as String);
          if (event is Map && event['type'] == 'credential_changed') _changes.add(null);
        } catch (_) {
          // Ignore malformed notification frames; D1 remains the source of truth.
        }
      }, onDone: _scheduleReconnect, onError: (_) => _scheduleReconnect());
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_closed || _reconnectTimer?.isActive == true) return;
    _changes.add(null);
    _reconnectAttempt = _reconnectAttempt < 6 ? _reconnectAttempt + 1 : 6;
    final seconds = 1 << (_reconnectAttempt - 1);
    _reconnectTimer = Timer(Duration(seconds: seconds > 30 ? 30 : seconds), () {
      _reconnectTimer = null;
      unawaited(_openRealtime());
    });
  }

  Future<void> disconnectRealtime() async {
    _closed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    await _socket?.close();
    _socket = null;
  }

  Future<void> close() async {
    await disconnectRealtime();
    await _changes.close();
    _client.close();
  }
}
