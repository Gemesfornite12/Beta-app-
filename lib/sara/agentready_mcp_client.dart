import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class AgentReadyMcpServer {
  const AgentReadyMcpServer({required this.id, required this.name, required this.state});
  final String id;
  final String name;
  final String state;
}

class AgentReadyMcpClient {
  AgentReadyMcpClient({
    required this.uid,
    Uri? baseUri,
    http.Client? client,
    Future<String> Function()? tokenProvider,
  })  : _baseUri = baseUri ?? Uri.parse(workerUrl),
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _tokenProvider = tokenProvider;

  static const workerUrl = String.fromEnvironment(
    'AGENTREADY_MCP_WORKER_URL',
    defaultValue: 'https://mcp-client-cloudflare-integracion-staging.gonzalez24029.workers.dev',
  );
  static const endpointUrl = 'https://agentready-tools.com/mcp';
  static const provider = 'agentready-tools';
  static const allowedTools = <String>[
    'search_tools',
    'get_tool',
    'list_categories',
    'related_tools',
  ];
  static const _allowedHosts = {
    'mcp-client-cloudflare-integracion-staging.gonzalez24029.workers.dev',
  };

  final String uid;
  final Uri _baseUri;
  final http.Client _client;
  final bool _ownsClient;
  final Future<String> Function()? _tokenProvider;

  Future<String> _token() async {
    if (_tokenProvider != null) {
      final value = await _tokenProvider();
      if (value.isEmpty) throw StateError('La sesión Firebase no tiene un token válido.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('Inicia sesión con tu cuenta Firebase para administrar AgentReady Tools.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo obtener el token de Firebase.');
    return value;
  }

  Uri _uri(String path) {
    if (_baseUri.scheme != 'https' ||
        !_allowedHosts.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment ||
        _baseUri.port != 443) {
      throw StateError('El Worker de conexiones MCP no es válido.');
    }
    return _baseUri.replace(
      path: '/agents/my-agent/${Uri.encodeComponent(uid)}$path',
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
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    late final http.Response response;
    if (method == 'POST') {
      response = await _client.post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 45));
    } else if (method == 'DELETE') {
      response = await _client.delete(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
    } else {
      response = await _client.get(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
    }
    Map<String, dynamic> decoded;
    try {
      final value = jsonDecode(response.body);
      if (value is! Map<String, dynamic>) throw const FormatException();
      decoded = value;
    } on FormatException {
      throw StateError('El Worker de conexiones MCP devolvió una respuesta no válida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'mcp_request_failed';
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw StateError('Firebase no autorizó esta conexión.');
      }
      if (code == 'secure_mcp_egress_not_configured') {
        throw StateError('El gateway seguro de MCP todavía no está configurado en el Worker.');
      }
      throw StateError('La conexión MCP respondió $code (${response.statusCode}).');
    }
    return decoded;
  }

  List<AgentReadyMcpServer> _serversFrom(Map<String, dynamic> response) {
    final container = response['servers'];
    final rawServers = container is Map<String, dynamic> ? container['servers'] : container;
    if (rawServers is! Map) return const [];
    final servers = <AgentReadyMcpServer>[];
    for (final entry in rawServers.entries) {
      if (entry.key is! String || entry.value is! Map) continue;
      final value = Map<String, dynamic>.from(entry.value as Map);
      final name = value['name'];
      if (name is! String) continue;
      final state = value['state'] is String
          ? value['state'] as String
          : value['lifecycle'] is String ? value['lifecycle'] as String : 'registered';
      servers.add(AgentReadyMcpServer(id: entry.key as String, name: name, state: state));
    }
    return List.unmodifiable(servers);
  }

  Future<List<AgentReadyMcpServer>> listServers() async =>
      _serversFrom(await _request('/servers'));

  Future<List<AgentReadyMcpServer>> connectCatalog() async {
    await _request('/add-mcp', method: 'POST', body: {
      'name': 'AgentReady Tools',
      'url': endpointUrl,
      'provider': provider,
      'allowed_read_only_tools': allowedTools,
    });
    return listServers();
  }

  Future<List<AgentReadyMcpServer>> disconnect(String serverId) async {
    if (serverId.isEmpty || serverId.length > 128 ||
        RegExp(r'[\u0000-\u001f/\\]').hasMatch(serverId)) {
      throw StateError('Identificador de servidor no válido.');
    }
    await _request('/servers/${Uri.encodeComponent(serverId)}', method: 'DELETE');
    return listServers();
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}