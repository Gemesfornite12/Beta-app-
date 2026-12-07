import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'agentready_mcp_client.dart';

class AgentReadyMcpConnectionsScreen extends StatefulWidget {
  const AgentReadyMcpConnectionsScreen({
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
  State<AgentReadyMcpConnectionsScreen> createState() => _AgentReadyMcpConnectionsScreenState();
}

class _AgentReadyMcpConnectionsScreenState extends State<AgentReadyMcpConnectionsScreen> {
  late final AgentReadyMcpClient _api = AgentReadyMcpClient(
    uid: widget.uid,
    baseUri: widget.baseUri,
    client: widget.client,
    tokenProvider: widget.tokenProvider,
  );
  List<AgentReadyMcpServer> _servers = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  AgentReadyMcpServer? get _catalogServer {
    for (final server in _servers) {
      if (server.name == 'AgentReady Tools') return server;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  String _message(Object error) => error.toString().replaceFirst('Bad state: ', '');

  Future<void> _refresh() async {
    if (_loading == false && mounted) setState(() { _loading = true; _error = null; });
    try {
      final result = await _api.listServers();
      if (!mounted) return;
      setState(() { _servers = result; _loading = false; _error = null; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = _message(error); _loading = false; });
    }
  }

  Future<void> _connect() async {
    if (_saving || _catalogServer != null) return;
    setState(() { _saving = true; _error = null; _notice = null; });
    try {
      final result = await _api.connectCatalog();
      if (!mounted) return;
      setState(() {
        _servers = result;
        _notice = 'AgentReady Tools conectado a tu cuenta. Sara puede consultar el catálogo mediante MCP.';
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = _message(error); _saving = false; });
    }
  }

  Future<void> _disconnect() async {
    final server = _catalogServer;
    if (server == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desconectar AgentReady Tools'),
        content: const Text('Se eliminará la conexión MCP de esta cuenta. No se borrará tu cuenta de AgentReady Tools.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Desconectar')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() { _saving = true; _error = null; _notice = null; });
    try {
      final result = await _api.disconnect(server.id);
      if (!mounted) return;
      setState(() { _servers = result; _notice = 'AgentReady Tools desconectado.'; _saving = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = _message(error); _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = _catalogServer != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AgentReady Tools · MCP'),
        actions: [
          IconButton(
            tooltip: 'Actualizar estado',
            onPressed: _loading || _saving ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.hub_outlined, size: 30),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('Catálogo de herramientas', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
                    if (connected) const Chip(label: Text('Conectado'), avatar: Icon(Icons.check_circle, size: 17)),
                  ]),
                  const SizedBox(height: 12),
                  const Text('La conexión usa tu sesión Firebase de OmniStudio y el Worker MCP privado. No necesitas pegar claves ni tokens.'),
                  const SizedBox(height: 12),
                  const Text('Solo se habilitan cuatro operaciones de lectura: buscar herramientas, consultar una ficha, listar categorías y ver alternativas relacionadas.'),
                  const SizedBox(height: 8),
                  const SelectableText('https://agentready-tools.com/mcp', style: TextStyle(color: Colors.white60, fontSize: 12)),
                  const SizedBox(height: 16),
                  if (!connected)
                    FilledButton.icon(
                      key: const ValueKey('agentready-connect'),
                      onPressed: _saving || _loading ? null : _connect,
                      icon: _saving ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link),
                      label: Text(_saving ? 'Conectando…' : 'Conectar AgentReady Tools'),
                    )
                  else
                    OutlinedButton.icon(
                      key: const ValueKey('agentready-disconnect'),
                      onPressed: _saving ? null : _disconnect,
                      icon: const Icon(Icons.link_off),
                      label: Text(_saving ? 'Procesando…' : 'Desconectar'),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            const Card(child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('Seguridad: el Worker limita este proveedor a search_tools, get_tool, list_categories y related_tools. No se habilitan publicaciones en la comunidad ni herramientas de escritura. Composio y las cuentas conectadas de Sara permanecen sin cambios.'),
            )),
            if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (_error != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, key: const ValueKey('agentready-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
            if (_notice != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_notice!, key: const ValueKey('agentready-notice'), style: const TextStyle(color: Colors.greenAccent)),
            ),
            const SizedBox(height: 18),
            const Text('Conexiones de esta cuenta', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            if (!_loading && _servers.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Text('Todavía no hay servidores MCP conectados a este espacio.', style: TextStyle(color: Colors.white70))),
            for (final server in _servers)
              Card(
                child: ListTile(
                  leading: Icon(server.name == 'AgentReady Tools' ? Icons.hub : Icons.dns_outlined),
                  title: Text(server.name),
                  subtitle: Text('Estado: ${server.state}'),
                  trailing: server.name == 'AgentReady Tools' ? const Icon(Icons.verified_outlined, color: Colors.greenAccent) : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}