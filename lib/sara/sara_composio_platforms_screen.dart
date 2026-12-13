import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Per-user Composio platform discovery and OAuth connection UI.
/// Catalog discovery is separate from permission to execute tools.
class SaraComposioPlatformsScreen extends StatefulWidget {
  const SaraComposioPlatformsScreen({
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
  State<SaraComposioPlatformsScreen> createState() => _SaraComposioPlatformsScreenState();
}

class _SaraComposioPlatformsScreenState extends State<SaraComposioPlatformsScreen> {
  static const _stagingHost = 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(
    const String.fromEnvironment('SARA_API_BASE_URL',
      defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'),
  );
  late final http.Client _client = widget.client ?? http.Client();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _catalog = [];
  String? _nextCursor;
  int? _totalItems;
  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, dynamic>> _tools = [];
  bool _loading = true;
  bool _searching = false;
  bool _connecting = false;
  String? _selectedToolkit;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para administrar las integraciones.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return token;
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET'}) async {
    if (_baseUri.scheme != 'https' || _baseUri.host != _stagingHost ||
        _baseUri.port != 443 || _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery || _baseUri.hasFragment) {
      throw StateError('Las integraciones Composio están habilitadas solo en Sara Staging.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = {'accept': 'application/json', 'authorization': 'Bearer $token'};
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers).timeout(const Duration(seconds: 30))
        : await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  Future<void> _searchPlatforms({String? cursor}) async {
    if (_searching) return;
    final append = cursor != null;
    setState(() {
      _searching = true;
      _error = null;
      if (!append) {
        _catalog = [];
        _nextCursor = null;
        _totalItems = null;
      }
    });
    try {
      final params = <String, String>{'limit': '100'};
      final query = _search.text.trim();
      if (query.isNotEmpty) params['search'] = query;
      if (cursor != null) params['cursor'] = cursor;
      final path = Uri(path: '/v1/integrations/composio/toolkits', queryParameters: params).toString();
      final result = await _request(path);
      final items = result['items'];
      if (items is! List) throw StateError('El catálogo de plataformas devolvió un formato inválido.');
      final next = result['next_cursor'];
      if (next != null && (next is! String || next.length > 512)) {
        throw StateError('El catálogo devolvió un cursor inválido.');
      }
      final total = result['total_items'];
      if (total != null && total is! num) throw StateError('El total de plataformas no es válido.');
      if (!mounted) return;
      setState(() {
        final page = items.whereType<Map<String, dynamic>>().toList();
        final combined = append ? [..._catalog, ...page] : page;
        final seen = <String>{};
        _catalog = combined.where((item) {
          final slug = item['slug'];
          return slug is String && seen.add(slug);
        }).toList();
        _nextCursor = next as String?;
        _totalItems = total is num ? total.toInt() : null;
        _searching = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = _message(error); _searching = false; });
    }
  }

  String _message(Object error) => error.toString().replaceFirst('Bad state: ', '');

  Future<void> _refresh() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/status');
      final accounts = result['connected_accounts'];
      final sessions = result['sessions'];
      final tools = result['discovered_tools'];
      if (accounts is! List || sessions is! List || tools is! List) {
        throw StateError('El estado de Composio devolvió listas inválidas.');
      }
      if (!mounted) return;
      setState(() {
        _accounts = accounts.whereType<Map<String, dynamic>>().toList();
        _sessions = sessions.whereType<Map<String, dynamic>>().toList();
        _tools = tools.whereType<Map<String, dynamic>>().toList();
        _loading = false;
      });
      await _searchPlatforms();
    } catch (error) {
      if (mounted) setState(() { _error = _message(error); _loading = false; });
    }
  }

  Future<void> _connect(String toolkit, String name) async {
    if (_connecting) return;
    setState(() { _connecting = true; _error = null; _notice = null; });
    try {
      final result = await _request('/v1/integrations/composio/$toolkit/connect', method: 'POST');
      final redirect = result['redirect_url'];
      if (redirect is! String) throw StateError('Composio no devolvió el enlace de autorización.');
      final uri = Uri.tryParse(redirect);
      if (uri == null || uri.scheme != 'https' ||
          !{'app.composio.dev', 'connect.composio.dev'}.contains(uri.host) ||
          uri.userInfo.isNotEmpty) {
        throw StateError('El enlace de autorización no es válido.');
      }
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) throw StateError('No se pudo abrir la autorización de Composio.');
      if (!mounted) return;
      setState(() {
        _selectedToolkit = toolkit;
        _notice = 'Se abrió la autorización de $name. Cuando termines, pulsa “Actualizar conexiones”.';
        _connecting = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = _message(error); _connecting = false; });
    }
  }

  Future<void> _loadTools(String toolkit) async {
    setState(() { _selectedToolkit = toolkit; _loading = true; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/$toolkit/tools');
      final items = result['items'];
      if (items is! List) throw StateError('La lista de herramientas no es válida.');
      if (!mounted) return;
      setState(() {
        _tools = [..._tools.where((item) => item['toolkit'] != toolkit),
          ...items.whereType<Map<String, dynamic>>().map((item) => {...item, 'toolkit': toolkit})];
        _loading = false;
        _notice = 'Catálogo de $toolkit actualizado automáticamente.';
      });
    } catch (error) {
      if (mounted) setState(() { _error = _message(error); _loading = false; });
    }
  }

  bool _isConnected(String toolkit) =>
      _accounts.any((row) => row['toolkit'] == toolkit && row['status'] == 'ACTIVE');

  bool _hasSession(String toolkit) =>
      _sessions.any((row) => row['toolkit'] == toolkit);

  String _connectionLabel(String toolkit) {
    if (_isConnected(toolkit)) return 'Conectada';
    if (_hasSession(toolkit)) return 'Autorización pendiente';
    return 'No conectada';
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final tool in _tools) {
      final toolkit = tool['toolkit'];
      if (toolkit is String) (grouped[toolkit] ??= []).add(tool);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Plataformas · Composio'),
        actions: [
          IconButton(
            tooltip: 'Actualizar conexiones',
            onPressed: _loading || _connecting ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Card(child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('Busca una plataforma, conecta tu propia cuenta mediante OAuth y Sara descubrirá automáticamente sus herramientas. Descubrir herramientas no concede permiso para ejecutarlas.'),
            )),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('composio-platform-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _searchPlatforms(),
              decoration: InputDecoration(
                labelText: 'Buscar plataformas',
                hintText: 'YouTube, Slack, GitHub, Spotify…',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: 'Buscar',
                  onPressed: _searching ? null : _searchPlatforms,
                  icon: _searching
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.arrow_forward),
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            if (_catalog.isNotEmpty) ...[
              Text(_totalItems == null ? 'Plataformas disponibles' : 'Plataformas disponibles · ${_catalog.length} de $_totalItems', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              for (final item in _catalog)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.apps),
                    title: Text(item['name'] as String? ?? item['slug'] as String? ?? 'Plataforma'),
                    subtitle: Text(
                      '${item['description'] ?? ''}${item['tools_count'] is num ? '\n${item['tools_count']} herramientas' : ''}',
                      maxLines: 3, overflow: TextOverflow.ellipsis,
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: _connecting || _loading || item['slug'] is! String
                          ? null
                          : () => _connect(item['slug'] as String, item['name'] as String? ?? item['slug'] as String),
                      child: Text(_connecting ? 'Abriendo…' : _isConnected(item['slug'] as String? ?? '') ? 'Conectada' : 'Conectar'),
                    ),
                  ),
                ),
            ] else if (!_searching && !_loading)
              const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Escribe una plataforma y pulsa buscar.')),
            if (_nextCursor != null)
              OutlinedButton.icon(
                key: const ValueKey('composio-platform-load-more'),
                onPressed: _searching || _loading ? null : () => _searchPlatforms(cursor: _nextCursor),
                icon: const Icon(Icons.expand_more),
                label: const Text('Cargar más plataformas'),
              ),
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(child: Text('Mis plataformas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              TextButton(onPressed: _loading ? null : _refresh, child: const Text('Actualizar conexiones')),
            ]),
            if (_loading) const Center(child: Padding(
              padding: EdgeInsets.all(20), child: CircularProgressIndicator(),
            )),
            for (final session in _sessions)
              Card(child: ListTile(
                leading: const Icon(Icons.link, color: Colors.green),
                title: Text(session['toolkit'] as String? ?? 'Plataforma'),
                subtitle: Text('${_connectionLabel(session['toolkit'] as String? ?? '')} · ${grouped[session['toolkit']]?.length ?? 0} herramientas descubiertas'),
                trailing: IconButton(
                  tooltip: 'Ver herramientas',
                  onPressed: _loading || session['toolkit'] is! String
                      ? null : () => _loadTools(session['toolkit'] as String),
                  icon: const Icon(Icons.list_alt),
                ),
              )),
            if (!_loading && _sessions.isEmpty)
              const Text('Todavía no hay plataformas conectadas a esta cuenta.'),
            if (_selectedToolkit != null) ...[
              const SizedBox(height: 12),
              Text('Herramientas · $_selectedToolkit', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              for (final tool in _tools.where((item) => item['toolkit'] == _selectedToolkit))
                Card(child: ListTile(
                  title: Text(tool['name'] as String? ?? tool['slug'] as String? ?? 'Herramienta'),
                  subtitle: Text(tool['slug'] as String? ?? ''),
                  trailing: const Chip(label: Text('Descubierta')),
                )),
            ],
            if (_error != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, key: const ValueKey('composio-platform-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
            if (_notice != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_notice!, key: const ValueKey('composio-platform-notice'),
                style: const TextStyle(color: Colors.greenAccent)),
            ),
            const Card(child: Padding(
              padding: EdgeInsets.all(14),
              child: Text('Seguridad: OAuth por usuario. El catálogo se actualiza automáticamente; las acciones de escritura, borrado o publicación no se habilitan por aparecer en la lista.'),
            )),
          ],
        ),
      ),
    );
  }
}
