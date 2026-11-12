import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'google_workspace_screen.dart';

/// Read-only Google OAuth connection for Gmail, Drive metadata and Calendar events.
class GoogleIntegrationCard extends StatefulWidget {
  const GoogleIntegrationCard({super.key});

  @override
  State<GoogleIntegrationCard> createState() => _GoogleIntegrationCardState();
}

class _GoogleIntegrationCardState extends State<GoogleIntegrationCard> {
  static final Uri _baseUri = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  final http.Client _client = http.Client();
  bool _loading = false;
  bool _connected = false;
  String? _account;
  String? _error;
  String? _notice;
  List<String> _scopes = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET'}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para conectar Google.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    final headers = {'accept': 'application/json', 'authorization': 'Bearer $token'};
    final uri = _baseUri.resolve(path);
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers)
        : method == 'DELETE'
            ? await _client.delete(uri, headers: headers)
            : await _client.get(uri, headers: headers);
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw StateError('Respuesta no válida del servidor (${response.statusCode}).');
    }
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Respuesta no válida del servidor.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('${decoded['error'] ?? 'google_request_failed'} (${response.statusCode})');
    }
    return decoded;
  }

  Future<void> _refresh() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final status = await _request('/v1/integrations/google');
      if (mounted) {
        setState(() {
          _connected = status['connected'] == true;
          _account = status['account'] as String?;
          _scopes = (status['scopes'] is List)
              ? (status['scopes'] as List).whereType<String>().toList()
              : const [];
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _connect() async {
    setState(() { _loading = true; _error = null; _notice = null; });
    try {
      final result = await _request('/v1/integrations/google/connect', method: 'POST');
      final value = result['authorization_url'];
      if (value is! String || !value.startsWith('https://accounts.google.com/o/oauth2/')) {
        throw StateError('Google no devolvió una URL oficial de autorización.');
      }
      final opened = await launchUrl(Uri.parse(value), mode: LaunchMode.externalApplication);
      if (!opened) throw StateError('No se pudo abrir el navegador para autorizar Google.');
      if (mounted) {
        setState(() {
          _notice = 'Autoriza el acceso en Google. Luego vuelve a Sara y pulsa Actualizar estado.';
        });
      }
    } catch (error) {
      if (mounted) setState(() { _error = error.toString(); });
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desconectar Google'),
        content: const Text('Sara dejará de consultar Gmail, Google Drive y Calendar. No se borrará ningún archivo, correo ni evento.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Desconectar')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() { _loading = true; _error = null; });
    try {
      await _request('/v1/integrations/google', method: 'DELETE');
      if (mounted) {
        setState(() {
          _connected = false;
          _account = null;
          _scopes = const [];
          _notice = 'Google se desconectó de Sara.';
        });
      }
    } catch (error) {
      if (mounted) setState(() { _error = error.toString(); });
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.cloud_outlined, size: 28),
          const SizedBox(width: 10),
          Expanded(child: Text('Google', style: Theme.of(context).textTheme.titleMedium)),
          if (_loading)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            Icon(_connected ? Icons.check_circle : Icons.link_off,
                color: _connected ? Colors.green : null),
        ]),
        const SizedBox(height: 8),
        Text(_connected
            ? 'Conectado como ${_account ?? "cuenta Google"}'
            : 'Conecta Gmail, Google Drive y Calendar. Las operaciones de escritura requieren tu confirmación.'),
        if (_connected) ...[
          const SizedBox(height: 6),
          const Text('Gmail, Drive y Calendar conectados a Sara. Las operaciones que modifican o envían datos requieren confirmación explícita.'),
          if (_scopes.isNotEmpty)
            Text('${_scopes.length} permisos OAuth concedidos.',
                style: Theme.of(context).textTheme.bodySmall),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        if (_notice != null) ...[
          const SizedBox(height: 8),
          Text(_notice!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (!_connected)
            FilledButton.icon(
              onPressed: _loading ? null : _connect,
              icon: const Icon(Icons.link),
              label: const Text('Conectar Google'),
            )
          else
            OutlinedButton.icon(
              onPressed: _loading ? null : _disconnect,
              icon: const Icon(Icons.link_off),
              label: const Text('Desconectar'),
            ),
          if (_connected)
            FilledButton.icon(
              onPressed: _loading
                  ? null
                  : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GoogleWorkspaceScreen(),
                        ),
                      ),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Abrir herramientas'),
            ),
          OutlinedButton.icon(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Actualizar estado'),
          ),
        ]),
      ]),
    ),
  );
}
