import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// User-owned remote MCP registry. Registration is limited to public HTTPS
/// endpoints and explicitly allowlisted read-only tool names.
class SaraMcpConnectionsScreen extends StatefulWidget {
  const SaraMcpConnectionsScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  @override
  State<SaraMcpConnectionsScreen> createState() => _SaraMcpConnectionsScreenState();
}

class _SaraMcpConnectionsScreenState extends State<SaraMcpConnectionsScreen> {
  static const _mcpWorkerHost = 'mcp-client-cloudflare-integracion-staging.gonzalez24029.workers.dev';
  late final Uri _baseUri = widget.baseUri ?? Uri.parse('https://$_mcpWorkerHost');
  late final http.Client _client = widget.client ?? http.Client();
  final _name = TextEditingController();
  final _provider = TextEditingController();
  final _url = TextEditingController();
  final _tools = TextEditingController();
  List<Map<String, dynamic>> _servers = [];
  bool _loading = false;
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _name.dispose();
    _provider.dispose();
    _url.dispose();
    _tools.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _getToken() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isNotEmpty) return token;
    } else {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null && user.uid == widget.uid) {
        final token = await user.getIdToken();
        if (token != null && token.isNotEmpty) return token;
      }
    }
    throw StateError('Inicia sesión de nuevo para administrar tus servidores MCP.');
  }

  Future<Map<String, dynamic>> _request(String method, {Map<String, dynamic>? body}) async {
    if (_baseUri.scheme != 'https' || _baseUri.host != _mcpWorkerHost ||
        _baseUri.port != 443 || _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery || _baseUri.hasFragment ||
        (method != 'GET' && method != 'POST')) {
      throw StateError('La conexión MCP solo puede usar el Worker autorizado de Sara Staging.');
    }
    final token = await _getToken();
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final userRoute = '/agents/my-agent/${Uri.encodeComponent(widget.uid)}';
    final uri = _baseUri.resolve('$userRoute/${method == 'GET' ? 'servers' : 'add-mcp'}');
    final response = method == 'GET'
        ? await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30))
        : await _client.post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 30));
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw StateError('Sara devolvió una respuesta MCP no válida.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta MCP no válida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'mcp_request_failed';
      throw StateError(_friendlyError(response.statusCode, code));
    }
    return decoded;
  }

  String _friendlyError(int status, String code) {
    if (status == 401 || code.contains('reauthorization_required') || code == 'unauthorized') {
      return 'La sesión o autorización venció. Vuelve a iniciar sesión y autoriza de nuevo la conexión MCP desde Sara. No se completó la operación.';
    }
    if (status == 403 || code.contains('insufficient_permissions') || code.contains('forbidden')) {
      return 'Faltan permisos para esta operación. Sara no la completó ni cambiará a otra conexión para evitar el bloqueo. Autoriza el permiso específico que solicita el proveedor y vuelve a intentarlo. Código: $code.';
    }
    if (status == 404 || code.contains('not_found')) {
      return 'El servidor o recurso no existe o no está visible para esta cuenta. Verifica la URL y los permisos de acceso. Código: $code.';
    }
    if (status == 429 || code.contains('rate_limited')) {
      return 'El proveedor limitó temporalmente las solicitudes. Espera antes de volver a intentarlo. Código: $code.';
    }
    if (status >= 500 || code.contains('unavailable') || code.contains('timeout')) {
      return 'No se pudo verificar el estado del proveedor. La causa puede ser una interrupción temporal; Sara no asumirá que faltan permisos. Código: $code.';
    }
    return 'No se pudo completar la operación (HTTP $status). Código: $code.';
  }

  Future<List<Map<String, dynamic>>> _fetchServers() async {
    final result = await _request('GET');
    final raw = result['servers'];
    final serverMap = raw is Map ? raw['servers'] : null;
    return raw is List
        ? raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
        : serverMap is Map
            ? serverMap.entries.where((entry) => entry.value is Map).map((entry) => {
                'server_id': entry.key.toString(),
                ...Map<String, dynamic>.from(entry.value as Map),
              }).toList()
            : <Map<String, dynamic>>[];
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; _notice = null; });
    try {
      final servers = await _fetchServers();
      if (!mounted) return;
      setState(() { _servers = servers; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString().replaceFirst('Bad state: ', ''); });
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        duration: const Duration(seconds: 4),
      ));
  }

  Future<void> _connectAgentReady() async {
    debugPrint('[Sara MCP] AgentReady action started; saving=$_saving');
    if (_saving) return;
    setState(() {
      _notice = 'Toque recibido. Preparando conexión con AgentReady Tools…';
      _error = null;
    });
    _showFeedback('Toque recibido: iniciando AgentReady Tools.');
    _name.text = 'AgentReady Tools';
    _provider.text = 'agentready-tools';
    _url.text = 'https://agentready-tools.com/mcp';
    _tools.text = 'search_tools, get_tool, list_categories, related_tools';
    debugPrint('[Sara MCP] AgentReady form populated; starting registration');
    await _register();
    debugPrint('[Sara MCP] AgentReady registration handler completed');
  }

  Future<void> _register() async {
    if (_saving) return;
    final name = _name.text.trim();
    final provider = _provider.text.trim().toLowerCase();
    final endpoint = _url.text.trim();
    final tools = _tools.text.split(RegExp(r'[,\n]'))
        .map((value) => value.trim()).where((value) => value.isNotEmpty).toSet().toList();
    final parsed = Uri.tryParse(endpoint);
    if (name.length < 2 || name.length > 80 ||
        !RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(provider) ||
        parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty || parsed.hasFragment ||
        tools.isEmpty || tools.length > 64 ||
        tools.any((tool) => tool.length > 128 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(tool))) {
      setState(() => _error = 'Revisa el nombre, proveedor, URL HTTPS y la lista de herramientas de solo lectura.');
      return;
    }
    debugPrint('[Sara MCP] validation passed for "$name"; starting POST');
    setState(() { _saving = true; _error = null; _notice = null; });
    try {
      await _request('POST', body: {
        'name': name,
        'url': endpoint,
        'provider': provider,
        'allowed_read_only_tools': tools,
      });
      debugPrint('[Sara MCP] POST completed; requesting persisted server list');
      // A successful POST only means the Worker accepted the request. Verify
      // the authoritative per-user list before clearing the user's form.
      final servers = await _fetchServers();
      debugPrint('[Sara MCP] GET completed; persisted server count=${servers.length}; names=${servers.map((server) => server['name']).toList()}');
      final isSaved = servers.any((server) => server['name'] == name);
      if (!isSaved) {
        throw StateError(
          'Sara aceptó la solicitud, pero el servidor no aparece en la lista guardada. Los datos del formulario se conservaron.',
        );
      }
      if (!mounted) return;
      setState(() {
        _servers = servers;
        _notice = 'Servidor guardado y visible en la lista.';
        _name.clear();
        _provider.clear();
        _url.clear();
        _tools.clear();
      });
      _showFeedback('AgentReady Tools guardado y visible en tu lista.');
    } catch (error, stackTrace) {
      debugPrint('[Sara MCP] registration failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        final message = error.toString().replaceFirst('Bad state: ', '');
        setState(() => _error = message);
        _showFeedback(message, isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _field(Map<String, dynamic> server, String key, [String fallback = '—']) {
    final value = server[key];
    return value is String && value.isNotEmpty ? value : fallback;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Sara · Conectar MCP'),
      actions: [
        IconButton(
          key: const ValueKey('sara-mcp-refresh'),
          tooltip: 'Actualizar servidores',
          onPressed: _loading ? null : _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_notice != null) Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(_notice!, style: const TextStyle(color: Colors.greenAccent)),
        ),
        if (_error != null) Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
        Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.hub_outlined),
              SizedBox(width: 8),
              Text('Tus servidores MCP', style: TextStyle(fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 8),
            const Text('Registra un servidor MCP remoto para tu cuenta. Sara limita el registro a HTTPS público y a las herramientas de solo lectura que declares. Si una tarea necesita permisos adicionales, te indicará el bloqueo y qué autorización debes completar.'),
            const SizedBox(height: 8),
            const Text('Esta versión no solicita claves API ni OAuth. No pegues secretos aquí. La autenticación segura de servidores que la requieran se habilitará mediante un flujo protegido.', style: TextStyle(color: Colors.orangeAccent)),
          ]),
        )),
        const SizedBox(height: 12),
        Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Catálogo público', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('Conecta AgentReady Tools sin copiar URLs ni configurar claves. Sara solo habilitará las cuatro herramientas de consulta de solo lectura.'),
            const SizedBox(height: 10),
            FilledButton.icon(
              key: const ValueKey('sara-mcp-connect-agentready'),
              onPressed: _saving ? null : _connectAgentReady,
              icon: _saving
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.hub_outlined),
              label: Text(_saving ? 'Conectando…' : 'Conectar AgentReady Tools'),
            ),
            const Divider(height: 28),
            const Text('Agregar servidor manualmente', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre para mostrar', hintText: 'Mi servidor Notion')),
            const SizedBox(height: 8),
            TextField(controller: _provider, decoration: const InputDecoration(labelText: 'Proveedor (identificador)', hintText: 'notion')),
            const SizedBox(height: 8),
            TextField(controller: _url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'URL HTTPS pública del MCP', hintText: 'https://mcp.example.com/mcp')),
            const SizedBox(height: 8),
            TextField(
              controller: _tools,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Herramientas de solo lectura permitidas',
                hintText: 'search_pages, get_page (separadas por coma)',
                helperText: 'Solo nombres de herramientas declaradas como lectura.',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('sara-mcp-register'),
              onPressed: _saving ? null : _register,
              icon: _saving
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.add_link),
              label: Text(_saving ? 'Registrando…' : 'Registrar MCP'),
            ),
          ]),
        )),
        const SizedBox(height: 16),
        Row(children: [
          const Expanded(child: Text('Servidores registrados', style: TextStyle(fontWeight: FontWeight.w700))),
          Text('${_servers.length}', style: const TextStyle(color: Colors.white70)),
        ]),
        if (_loading && _servers.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (_servers.isEmpty)
          const Card(child: Padding(
            padding: EdgeInsets.all(18),
            child: Text('Todavía no hay servidores MCP registrados para esta cuenta.'),
          ))
        else
          ..._servers.map((server) => Card(
            child: ListTile(
              leading: const Icon(Icons.hub_outlined),
              title: Text(_field(server, 'name')),
              subtitle: Text('${_field(server, 'provider', 'MCP')} · ${_field(server, 'status', _field(server, 'lifecycle', 'registrado'))}\n${_field(server, 'url', _field(server, 'endpoint_url', 'URL no disponible'))}'),
              isThreeLine: true,
            ),
          )),
      ],
    ),
  );
}
