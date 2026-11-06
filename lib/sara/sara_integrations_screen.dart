import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Provider-neutral REST and GraphQL connector management for Sara.
class SaraIntegrationsScreen extends StatefulWidget {
  const SaraIntegrationsScreen({super.key});

  @override
  State<SaraIntegrationsScreen> createState() => _SaraIntegrationsScreenState();
}

class _SaraIntegrationsScreenState extends State<SaraIntegrationsScreen> {
  static final Uri _baseUri = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  final _client = http.Client();
  final _name = TextEditingController();
  final _baseUrl = TextEditingController();
  final _path = TextEditingController(text: '/posts/1');
  final _query = TextEditingController(text: 'query { __typename }');
  List<Map<String, dynamic>> _connectors = [];
  String _protocol = 'rest';
  String? _error;
  String? _result;
  bool _loading = true;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _client.close();
    _name.dispose();
    _baseUrl.dispose();
    _path.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar los conectores.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer ' + token,
      if (body != null) 'content-type': 'application/json',
    };
    final uri = _baseUri.resolve(path);
    final encoded = body == null ? null : jsonEncode(body);
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: encoded)
        : method == 'DELETE'
            ? await _client.delete(uri, headers: headers)
            : await _client.get(uri, headers: headers);
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw StateError('Respuesta no válida del servidor (' + response.statusCode.toString() + ').');
    }
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta no válida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError(code + ' (' + response.statusCode.toString() + ')');
    }
    return decoded;
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/integrations');
      final raw = data['connectors'];
      final rows = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (mounted) setState(() { _connectors = rows; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _add() async {
    if (_name.text.trim().isEmpty || _baseUrl.text.trim().isEmpty) {
      setState(() => _error = 'Completa el nombre y la URL HTTPS.');
      return;
    }
    setState(() { _working = true; _error = null; _result = null; });
    try {
      await _request('/v1/integrations', method: 'POST', body: {
        'name': _name.text.trim(),
        'baseUrl': _baseUrl.text.trim(),
        'protocol': _protocol,
        'authMode': 'none',
        'allowedCapabilities': ['read'],
      });
      _name.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _test(Map<String, dynamic> connector) async {
    final id = connector['id'];
    if (id is! String) return;
    final path = _path.text.trim();
    if (!path.startsWith('/')) {
      setState(() => _error = 'La ruta debe comenzar con /.');
      return;
    }
    setState(() { _working = true; _error = null; _result = null; });
    try {
      final isGraphql = connector['protocol'] == 'graphql';
      final response = await _request('/v1/integrations/' + id + '/execute',
          method: 'POST',
          body: {
            'method': isGraphql ? 'POST' : 'GET',
            'path': path,
            if (isGraphql) 'body': {'query': _query.text.trim()},
          });
      if (mounted) {
        _result = const JsonEncoder.withIndent('  ').convert(response);
        setState(() {});
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> connector) async {
    final id = connector['id'];
    if (id is! String) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar conector'),
        content: Text('¿Eliminar ' + (connector['name'] as String? ?? 'esta API') + '?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (yes != true) return;
    setState(() { _working = true; _error = null; });
    try {
      await _request('/v1/integrations/' + id, method: 'DELETE');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('APIs externas', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Conecta endpoints HTTPS REST o GraphQL. Esta pantalla inicial permite APIs públicas sin autenticación. No pegues claves ni tokens aquí.'),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: _protocol,
            decoration: const InputDecoration(labelText: 'Protocolo', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'rest', child: Text('REST')),
              DropdownMenuItem(value: 'graphql', child: Text('GraphQL')),
            ],
            onChanged: _working ? null : (value) => setState(() {
              _protocol = value ?? 'rest';
              _path.text = _protocol == 'graphql' ? '/graphql' : '/posts/1';
            }),
          ),
          const SizedBox(height: 12),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(
            controller: _baseUrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'URL base HTTPS',
              hintText: 'https://jsonplaceholder.typicode.com',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(controller: _path, decoration: const InputDecoration(labelText: 'Ruta de prueba', border: OutlineInputBorder())),
          if (_protocol == 'graphql') ...[
            const SizedBox(height: 12),
            TextField(controller: _query, minLines: 2, maxLines: 5,
              decoration: const InputDecoration(labelText: 'Consulta GraphQL', border: OutlineInputBorder())),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _working ? null : _add,
            icon: const Icon(Icons.add_link),
            label: const Text('Agregar API de solo lectura'),
          ),
          const SizedBox(height: 20),
          Text('Mis conectores', style: Theme.of(context).textTheme.titleMedium),
          if (_loading) const Center(child: Padding(
            padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
          if (!_loading && _connectors.isEmpty) const Text('Todavía no tienes APIs conectadas.'),
          ..._connectors.map((connector) => Card(
            child: ListTile(
              leading: const Icon(Icons.api),
              title: Text(connector['name'] as String? ?? 'API'),
              subtitle: Text(
                (connector['protocol'] ?? 'rest').toString() + ' · ' +
                (connector['status'] ?? 'unknown').toString() + '\n' +
                (connector['base_url'] ?? '').toString(),
              ),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'test') _test(connector);
                  if (value == 'delete') _delete(connector);
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'test', child: Text('Probar lectura')),
                  PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                ],
              ),
            ),
          )),
          if (_working) const LinearProgressIndicator(),
          if (_error != null) Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (_result != null) ...[
            const SizedBox(height: 12),
            Text('Respuesta de la API', style: Theme.of(context).textTheme.titleMedium),
            SelectableText(_result!, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ],
      ),
    ),
  );
}
