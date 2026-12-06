import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class SaraMcpServer {
  const SaraMcpServer({
    required this.id,
    required this.name,
    required this.state,
  });

  final String id;
  final String name;
  final String state;
}

class SaraMcpSnapshot {
  const SaraMcpSnapshot({required this.servers, required this.discoveredTools});

  final List<SaraMcpServer> servers;
  final int discoveredTools;

  factory SaraMcpSnapshot.fromJson(Map<String, dynamic> json) {
    final payload = json['servers'];
    final state = payload is Map<String, dynamic> ? payload : <String, dynamic>{};
    final rawServers = state['servers'];
    final parsed = <SaraMcpServer>[];
    if (rawServers is Map) {
      for (final entry in rawServers.entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        final value = Map<String, dynamic>.from(entry.value as Map);
        parsed.add(SaraMcpServer(
          id: entry.key as String,
          name: value['name'] is String ? value['name'] as String : 'Servidor MCP',
          state: value['state'] is String ? value['state'] as String : 'unknown',
        ));
      }
    }
    final tools = state['tools'];
    return SaraMcpSnapshot(
      servers: List.unmodifiable(parsed),
      discoveredTools: tools is List ? tools.length : 0,
    );
  }
}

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
    'MCP_CLIENT_WORKER_URL',
    defaultValue: 'https://mcp-client-cloudflare-integracion.gonzalez24029.workers.dev',
  );
  static const _allowedHosts = {
    'mcp-client-cloudflare-integracion.gonzalez24029.workers.dev',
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

  Uri _uri(String path) {
    if (_baseUri.scheme != 'https' ||
        !_allowedHosts.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment ||
        _baseUri.port != 443) {
      throw StateError('La dirección del Worker MCP no está permitida.');
    }
    return _baseUri.replace(
      path: '/agents/my-agent/' + Uri.encodeComponent(uid) + '/' + path,
      query: null,
      fragment: null,
    );
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final token = await _token();
    final uri = _uri(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer ' + token,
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
      throw StateError('El Worker MCP devolvió una respuesta no válida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'mcp_request_failed';
      if (response.statusCode == 503 && code == 'secure_mcp_egress_not_configured') {
        throw StateError('El gateway seguro de Sara todavía no está configurado. No se guardó la conexión.');
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw StateError('Firebase no autorizó esta conexión MCP.');
      }
      throw StateError('Sara MCP respondió ' + code + ' (' + response.statusCode.toString() + ').');
    }
    return decoded;
  }

  Future<SaraMcpSnapshot> listServers() async =>
      SaraMcpSnapshot.fromJson(await _request('servers'));

  Future<SaraMcpSnapshot> addServer({required String name, required String url}) async {
    final normalizedName = name.trim();
    final normalizedUrl = url.trim();
    final endpoint = Uri.tryParse(normalizedUrl);
    if (normalizedName.isEmpty || normalizedName.length > 80 ||
        endpoint == null || endpoint.scheme != 'https' || endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty || endpoint.hasFragment ||
        (endpoint.hasPort && endpoint.port != 443)) {
      throw StateError('Usa un nombre y una URL HTTPS pública válida (puerto 443).');
    }
    final response = await _request('add-mcp', method: 'POST', body: {
      'name': normalizedName,
      'url': normalizedUrl,
    });
    return SaraMcpSnapshot.fromJson(response);
  }

  Future<SaraMcpSnapshot> reconnect(String serverId) async {
    final response = await _request(
      'servers/' + Uri.encodeComponent(serverId) + '/reconnect',
      method: 'POST',
      body: const <String, dynamic>{},
    );
    return SaraMcpSnapshot.fromJson(response);
  }

  Future<SaraMcpSnapshot> remove(String serverId) async {
    final response = await _request(
      'servers/' + Uri.encodeComponent(serverId),
      method: 'DELETE',
    );
    return SaraMcpSnapshot.fromJson(response);
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
