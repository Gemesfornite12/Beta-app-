import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class SaraMcpServer {
  const SaraMcpServer({required this.id, required this.name, required this.state});
  final String id;
  final String name;
  final String state;
}

class SaraMcpSnapshot {
  const SaraMcpSnapshot({required this.servers, this.discoveredTools = 0});
  final List<SaraMcpServer> servers;
  final int discoveredTools;

  factory SaraMcpSnapshot.fromJson(Map<String, dynamic> json) {
    final rawServers = json['servers'];
    final parsed = <SaraMcpServer>[];
    if (rawServers is List) {
      for (final raw in rawServers) {
        if (raw is! Map) continue;
        final value = Map<String, dynamic>.from(raw);
        final id = value['id'];
        if (id is! String || id.isEmpty) continue;
        parsed.add(SaraMcpServer(
          id: id,
          name: value['name'] is String ? value['name'] as String : 'Servidor MCP',
          state: value['lifecycle'] is String ? value['lifecycle'] as String : 'unknown',
        ));
      }
    }
    return SaraMcpSnapshot(servers: List.unmodifiable(parsed));
  }
}

/// Authenticated Flutter client for Sara's own MCP control-plane API.
/// This branch is pinned to Sara Staging; it never contacts Production or a
/// separate MCP proxy Worker.
class SaraMcpClient {
  SaraMcpClient({
    required this.uid,
    Uri? baseUri,
    http.Client? client,
    Future<String> Function()? tokenProvider,
  })  : _baseUri = baseUri ?? Uri.parse(workerUrl),
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _tokenProvider = tokenProvider;

  static const workerUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  static const _allowedHosts = {
    'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  };

  final String uid;
  final Uri _baseUri;
  final http.Client _client;
  final bool _ownsClient;
  final Future<String> Function()? _tokenProvider;

  Future<String> _token() async {
    if (_tokenProvider != null) {
      final token = await _tokenProvider!();
      if (token.isEmpty) throw StateError('La sesión Firebase no tiene un token válido.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('Inicia sesión con tu cuenta Firebase para administrar MCP.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo obtener el token de Firebase.');
    }
    return token;
  }

  Uri _uri() {
    if (_baseUri.scheme != 'https' ||
        !_allowedHosts.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment ||
        _baseUri.port != 443) {
      throw StateError('Esta función solo permite el Worker HTTPS de Sara Staging.');
    }
    return _baseUri.replace(path: '/v1/mcp/servers', query: null, fragment: null);
  }

  Future<Map<String, dynamic>> _request({
    String method = 'GET',
    Map<String, dynamic>? body,
    String? serverId,
  }) async {
    final token = await _token();
    final base = _uri();
    final uri = serverId == null
        ? base
        : base.replace(path: '${base.path}/${Uri.encodeComponent(serverId)}');
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    late final http.Response response;
    if (method == 'POST') {
      response = await _client.post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 35));
    } else if (method == 'DELETE') {
      response = await _client.delete(uri, headers: headers)
          .timeout(const Duration(seconds: 35));
    } else {
      response = await _client.get(uri, headers: headers)
          .timeout(const Duration(seconds: 35));
    }
    Map<String, dynamic> decoded;
    try {
      final value = jsonDecode(response.body);
      if (value is! Map<String, dynamic>) throw const FormatException();
      decoded = value;
    } on FormatException {
      throw StateError('El Worker de Sara devolvió una respuesta no válida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'mcp_request_failed';
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw StateError('Firebase no autorizó esta operación MCP.');
      }
      throw StateError('Sara respondió $code (${response.statusCode}).');
    }
    return decoded;
  }

  Future<SaraMcpSnapshot> listServers() async =>
      SaraMcpSnapshot.fromJson(await _request());

  /// Registers a remote endpoint as a draft only. It does not discover or
  /// execute remote tools; the UI must not call this "connected".
  Future<SaraMcpSnapshot> addServer({required String name, required String url}) async {
    final normalizedName = name.trim();
    final normalizedUrl = url.trim();
    final endpoint = Uri.tryParse(normalizedUrl);
    if (normalizedName.length < 2 || normalizedName.length > 64 ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _.-]{1,62}[A-Za-z0-9]$').hasMatch(normalizedName) ||
        endpoint == null || endpoint.scheme != 'https' || endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty || endpoint.hasFragment || endpoint.hasQuery ||
        (endpoint.hasPort && endpoint.port != 443)) {
      throw StateError('Usa un nombre válido y una URL HTTPS pública sin credenciales ni parámetros.');
    }
    await _request(method: 'POST', body: {
      'name': normalizedName,
      'kind': 'remote',
      'endpoint_url': normalizedUrl,
    });
    return listServers();
  }

  Future<SaraMcpSnapshot> remove(String serverId) async {
    await _request(method: 'DELETE', serverId: serverId);
    return listServers();
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
