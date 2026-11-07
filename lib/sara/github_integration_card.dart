import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Direct OAuth connection to Sara's owner-scoped GitHub connector.
class GitHubIntegrationCard extends StatefulWidget {
  const GitHubIntegrationCard({super.key});

  @override
  State<GitHubIntegrationCard> createState() => _GitHubIntegrationCardState();
}

class _GitHubIntegrationCardState extends State<GitHubIntegrationCard> {
  static final Uri _baseUri = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  final http.Client _client = http.Client();
  bool _loading = false;
  bool _connected = false;
  String? _account;
  String? _error;
  String? _notice;
  List<Map<String, dynamic>> _repositories = [];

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
    if (user == null) {
      throw StateError('Inicia sesión para conectar GitHub.');
    }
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
      throw StateError('${decoded['error'] ?? 'github_request_failed'} (${response.statusCode})');
    }
    return decoded;
  }

  Future<void> _refresh() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final status = await _request('/v1/integrations/github');
      final connected = status['connected'] == true;
      List<Map<String, dynamic>> repositories = [];
      if (connected) {
        final result = await _request('/v1/integrations/github/repos?per_page=30');
        final raw = result['repositories'];
        if (raw is List) {
          repositories = raw.whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item)).toList();
        }
      }
      if (mounted) {
        setState(() {
          _connected = connected;
          _account = status['account'] as String?;
          _repositories = repositories;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _connect() async {
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await _request('/v1/integrations/github/connect', method: 'POST');
      final value = result['authorization_url'];
      if (value is! String || !value.startsWith('https://github.com/login/oauth/authorize')) {
        throw StateError('GitHub no devolvió una URL oficial de autorización.');
      }
      final opened = await launchUrl(Uri.parse(value), mode: LaunchMode.externalApplication);
      if (!opened) {
        throw StateError('No se pudo abrir el navegador para autorizar GitHub.');
      }
      if (mounted) {
        setState(() {
          _notice = 'Autoriza el acceso en GitHub. Luego vuelve a Sara y pulsa Actualizar estado.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desconectar GitHub'),
        content: const Text('Sara dejará de acceder a tus repositorios. No se borrará ningún archivo ni repositorio de GitHub.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Desconectar')),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _request('/v1/integrations/github', method: 'DELETE');
      if (mounted) {
        setState(() {
          _connected = false;
          _account = null;
          _repositories = [];
          _notice = 'GitHub se desconectó de Sara.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.code, size: 28),
          const SizedBox(width: 10),
          Expanded(child: Text('GitHub', style: Theme.of(context).textTheme.titleMedium)),
          if (_loading)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            Icon(_connected ? Icons.check_circle : Icons.link_off,
                color: _connected ? Colors.green : null),
        ]),
        const SizedBox(height: 8),
        Text(_connected
            ? 'Conectado como ${_account ?? "cuenta GitHub"}'
            : 'Conecta GitHub para que Sara pueda consultar tus repositorios y archivos.'),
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
              label: const Text('Conectar GitHub'),
            )
          else
            OutlinedButton.icon(
              onPressed: _loading ? null : _disconnect,
              icon: const Icon(Icons.link_off),
              label: const Text('Desconectar'),
            ),
          OutlinedButton.icon(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Actualizar estado'),
          ),
        ]),
        if (_repositories.isNotEmpty) ...[
          const Divider(height: 24),
          Text('Repositorios accesibles', style: Theme.of(context).textTheme.titleSmall),
          ..._repositories.take(30).map((repo) => ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(repo['private'] == true ? Icons.lock_outline : Icons.public),
            title: Text(repo['full_name'] as String? ?? 'Repositorio'),
            subtitle: Text('Rama: ${repo['default_branch'] ?? "no indicada"}'),
          )),
        ],
      ]),
    ),
  );
}
