import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Slack OAuth connection and public-channel status for Sara.
class SlackIntegrationCard extends StatefulWidget {
  const SlackIntegrationCard({super.key});

  @override
  State<SlackIntegrationCard> createState() => _SlackIntegrationCardState();
}

class _SlackIntegrationCardState extends State<SlackIntegrationCard> {
  static final Uri _baseUri = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  final http.Client _client = http.Client();
  bool _loading = false;
  bool _connected = false;
  String? _workspace;
  String? _error;
  String? _notice;
  List<Map<String, dynamic>> _channels = [];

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
    if (user == null) throw StateError('Inicia sesión para conectar Slack.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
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
      throw StateError('Respuesta no válida del servidor (' + response.statusCode.toString() + ').');
    }
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta no válida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError((decoded['error'] ?? 'slack_request_failed').toString() +
          ' (' + response.statusCode.toString() + ')');
    }
    return decoded;
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await _request('/v1/integrations/slack');
      final connected = status['connected'] == true;
      List<Map<String, dynamic>> channels = [];
      if (connected) {
        final result = await _request('/v1/integrations/slack/channels');
        final raw = result['channels'];
        if (raw is List) {
          channels = raw.whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item)).toList();
        }
      }
      if (!mounted) return;
      setState(() {
        _connected = connected;
        _workspace = status['workspace'] as String?;
        _channels = channels;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _connect() async {
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await _request('/v1/integrations/slack/connect', method: 'POST');
      final value = result['authorization_url'];
      if (value is! String || !value.startsWith('https://slack.com/oauth/v2/authorize')) {
        throw StateError('Slack no devolvió una URL oficial de autorización.');
      }
      final opened = await launchUrl(Uri.parse(value), mode: LaunchMode.externalApplication);
      if (!opened) throw StateError('No se pudo abrir el navegador para autorizar Slack.');
      if (mounted) {
        setState(() {
          _notice = 'Autoriza Sara en Slack. Luego vuelve aquí y pulsa Actualizar estado.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desconectar Slack'),
        content: const Text('Sara dejará de consultar y publicar en el espacio de trabajo. No se borrarán mensajes de Slack.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Desconectar')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _request('/v1/integrations/slack', method: 'DELETE');
      if (mounted) {
        setState(() {
          _connected = false;
          _workspace = null;
          _channels = [];
          _notice = 'Slack se desconectó de Sara.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.tag, size: 28),
          const SizedBox(width: 10),
          Expanded(child: Text('Slack', style: Theme.of(context).textTheme.titleMedium)),
          if (_loading)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            Icon(_connected ? Icons.check_circle : Icons.link_off,
                color: _connected ? Colors.green : null),
        ]),
        const SizedBox(height: 8),
        Text(_connected
            ? 'Conectado al espacio ' + (_workspace ?? 'Slack')
            : 'Conecta tu espacio de trabajo para consultar canales y mensajes con Sara.'),
        const SizedBox(height: 4),
        const Text('Permisos iniciales: leer canales públicos y publicar mensajes. El bot debe estar invitado al canal.'),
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
              label: const Text('Conectar Slack'),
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
        if (_channels.isNotEmpty) ...[
          const Divider(height: 24),
          Text('Canales públicos (' + _channels.length.toString() + ')',
              style: Theme.of(context).textTheme.titleSmall),
          ..._channels.take(10).map((channel) => ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.tag),
            title: Text(channel['name'] as String? ?? 'Canal'),
            subtitle: Text(channel['is_member'] == true
                ? 'Bot miembro'
                : 'Invita al bot para leer y publicar'),
          )),
        ],
      ]),
    ),
  );
}
