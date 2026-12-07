import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'sara_mcp_client.dart';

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
  late final SaraMcpClient _api = SaraMcpClient(
    uid: widget.uid,
    baseUri: widget.baseUri,
    client: widget.client,
    tokenProvider: widget.tokenProvider,
  );
  final _name = TextEditingController();
  final _url = TextEditingController();
  SaraMcpSnapshot _snapshot = const SaraMcpSnapshot(servers: [], discoveredTools: 0);
  bool _loading = true;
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
    _url.dispose();
    _api.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _api.listServers();
      if (!mounted) return;
      setState(() {
        _snapshot = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  String _message(Object error) =>
      error.toString().replaceFirst('Bad state: ', '');

  Future<void> _add() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await _api.addServer(name: _name.text, url: _url.text);
      if (!mounted) return;
      setState(() {
        _snapshot = result;
        _name.clear();
        _url.clear();
        _notice = 'Borrador registrado en Sara Staging. La conexión y ejecución remota aún no están habilitadas.';
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _saving = false;
      });
    }
  }

  Future<void> _manage(SaraMcpServer server, {required bool reconnect}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = reconnect
          ? await _api.reconnect(server.id)
          : await _api.remove(server.id);
      if (!mounted) return;
      setState(() {
        _snapshot = result;
        _notice = 'Servidor MCP eliminado.';
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Icon(Icons.hub_outlined, size: 42, color: Color(0xFFB6A9FF)),
              const SizedBox(height: 12),
              const Text('Conexiones MCP',
                  style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text(
                'Registra servidores MCP como borradores en tu cuenta de Sara. Cada registro queda aislado por tu identidad Firebase.',
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 18),
              Card(
                color: const Color(0xFF191724),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Agregar servidor', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('mcp-server-name'),
                        controller: _name,
                        onChanged: (_) => setState(() {}),
                        maxLength: 80,
                        decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Mi servidor MCP'),
                      ),
                      TextField(
                        key: const ValueKey('mcp-server-url'),
                        controller: _url,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: const InputDecoration(labelText: 'URL HTTPS', hintText: 'https://servidor.example/mcp'),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const ValueKey('mcp-add-server'),
                        onPressed: _saving || _name.text.trim().isEmpty || _url.text.trim().isEmpty
                            ? null
                            : _add,
                        icon: const Icon(Icons.add_link),
                        label: Text(_saving ? 'Procesando…' : 'Registrar borrador'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Card(
                color: Color(0xFF191724),
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'Estado actual: solo se registra la dirección HTTPS como borrador. Sara todavía no se conecta al servidor, no descubre herramientas ni ejecuta tools/call. OAuth y credenciales externas no están habilitados. Nunca pegues contraseñas ni tokens en la URL.',
                    style: TextStyle(color: Colors.white70, height: 1.4),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, key: const ValueKey('mcp-error'), style: const TextStyle(color: Colors.orangeAccent)),
              ],
              if (_notice != null) ...[
                const SizedBox(height: 12),
                Text(_notice!, key: const ValueKey('mcp-notice'), style: const TextStyle(color: Colors.lightGreenAccent)),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(child: Text('Tus servidores', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600))),
                  TextButton.icon(
                    onPressed: _loading ? null : _refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Actualizar'),
                  ),
                ],
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_snapshot.servers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('Todavía no tienes servidores MCP conectados.', style: TextStyle(color: Colors.white70)),
                )
              else ...[
                Text(
                  '${_snapshot.servers.length} servidores registrados',
                  style: const TextStyle(color: Colors.white60),
                ),
                for (final server in _snapshot.servers)
                  Card(
                    color: const Color(0xFF191724),
                    child: ListTile(
                      leading: const Icon(Icons.hub_outlined),
                      title: Text(server.name),
                      subtitle: Text(server.state == 'draft'\n                          ? 'Borrador · puente remoto pendiente'\n                          : 'Estado: ${server.state}'),
                      trailing: PopupMenuButton<String>(
                        enabled: !_saving,
                        onSelected: (_) => _manage(server, reconnect: false),
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'reconnect', child: Text('Reconectar')),
                          PopupMenuItem(value: 'remove', child: Text('Eliminar')),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
}
