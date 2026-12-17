import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'sara_vault_local_key_store.dart';

/// Per-user Composio platform discovery and OAuth connection UI.
/// Catalog discovery is separate from permission to execute tools.
class SaraComposioPlatformsScreen extends StatefulWidget {
  const SaraComposioPlatformsScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.deviceIdProvider,
    this.initialToolkit,
    this.initialToolSlug,
    this.initialArguments = const {},
    this.initialToolName,
    this.initialApprovalId,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final Future<String> Function()? deviceIdProvider;
  final String? initialToolkit;
  final String? initialToolSlug;
  final Map<String, dynamic> initialArguments;
  final String? initialToolName;
  final String? initialApprovalId;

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
  final _deviceStore = SaraVaultLocalKeyStore();
  List<Map<String, dynamic>> _pendingApprovals = [];
  bool _approving = false;
  bool _initialActionOpened = false;
  bool _initialApprovalOpened = false;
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

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    if (_baseUri.scheme != 'https' || _baseUri.host != _stagingHost ||
        _baseUri.port != 443 || _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery || _baseUri.hasFragment) {
      throw StateError('Las integraciones Composio están habilitadas solo en Sara Staging.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final deviceId = await _deviceId();
    final headers = {'accept': 'application/json', 'authorization': 'Bearer $token', 'x-sara-device-id': deviceId};
    final response = method == 'POST'
        ? await _client.post(uri, headers: {...headers, if (body != null) 'content-type': 'application/json'}, body: body == null ? null : jsonEncode(body)).timeout(const Duration(seconds: 30))
        : await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  Future<String> _deviceId() => widget.deviceIdProvider?.call() ?? _deviceStore.getOrCreateDeviceId(ownerUid: widget.uid);

  Future<void> _ensureApprovalDevice() async {
    final deviceId = await _deviceId();
    final token = await _token();
    final response = await _client.post(
      _baseUri.resolve('/v1/vault/devices'),
      headers: {'authorization': 'Bearer $token', 'content-type': 'application/json', 'accept': 'application/json'},
      body: jsonEncode({'device_id': deviceId, 'platform': Platform.isIOS ? 'ios' : 'android', 'label': 'Sara · dispositivo actual'}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = (jsonDecode(response.body) as Map<String, dynamic>)['error'];
      throw StateError('No se pudo registrar este dispositivo para aprobar acciones (${code ?? response.statusCode}).');
    }
  }

  Future<void> _loadPendingApprovals() async {
    try {
      await _ensureApprovalDevice();
      final result = await _request('/v1/integrations/composio/approvals/pending');
      final values = result['approvals'];
      if (!mounted) return;
      setState(() => _pendingApprovals = values is List ? values.whereType<Map<String, dynamic>>().toList() : []);
      if (widget.initialApprovalId != null) await _openInitialApprovalIfNeeded();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _reviewApproval(Map<String, dynamic> item) async {
    final id = item['approval_id'];
    if (id is! String) return;
    final destructive = item['risk'] == 'destructive';
    final args = item['arguments'] is Map ? Map<String, dynamic>.from(item['arguments'] as Map) : <String, dynamic>{};
    final toolSlug = item['tool_slug']?.toString() ?? '';
    final channelCount = args.entries
        .where((entry) => entry.key.toLowerCase().contains('channel') && entry.value is List)
        .fold<int>(0, (count, entry) => count + (entry.value as List).length);
    final decision = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(destructive ? 'Confirmar acción destructiva' : 'Revisar acción de ${item['toolkit'] ?? 'Composio'}'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Servicio: ${item['toolkit'] ?? 'Composio'}'),
          const SizedBox(height: 6),
          Text('Acción: ${toolSlug.isEmpty ? 'sin nombre' : toolSlug}'),
          if (channelCount > 0) ...[
            const SizedBox(height: 8),
            Text('Canales incluidos en esta acción: $channelCount', style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.orangeAccent)),
          ],
          if (destructive) ...[
            const SizedBox(height: 12),
            const Text('Esta acción puede borrar o cambiar contenido y podría ser irreversible. No se ejecutará a menos que la apruebes aquí.', style: TextStyle(fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 12),
          const Text('Datos exactos enviados:'),
          const SizedBox(height: 4),
          SelectableText(const JsonEncoder.withIndent('  ').convert(args)),
          const SizedBox(height: 8),
          const Text('La aprobación es para esta operación exacta, se usa una sola vez y vence en cinco minutos.'),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, 'later'), child: const Text('Ahora no')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, 'reject'), child: const Text('Rechazar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, 'approve'), child: Text(destructive ? 'Aprobar borrado' : 'Aprobar y ejecutar')),
        ],
      ),
    );
    if (decision != 'approve' && decision != 'reject') return;
    if (decision == 'approve') {
      if (destructive && toolSlug.isEmpty) {
        setState(() => _error = 'No se puede aprobar: falta el identificador exacto de la herramienta.');
        return;
      }
      final finalConfirm = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => _ComposioDestructiveConfirmationDialog(
          toolSlug: toolSlug,
          toolkit: item['toolkit']?.toString() ?? 'Composio',
          destructive: destructive,
        ),
      );
      if (!mounted || finalConfirm != true) return;
    }
    setState(() => _approving = true);
    try {
      final approvalBody = decision == 'approve' && destructive
          ? <String, dynamic>{'confirmation': 'CONFIRMO', 'tool_slug': toolSlug, 'target': args}
          : const <String, dynamic>{};
      await _request('/v1/integrations/composio/approvals/$id/$decision', method: 'POST', body: approvalBody);
      if (mounted) setState(() => _notice = decision == 'approve' ? 'Aprobación registrada. La ejecución se limita a esta acción exacta.' : 'Acción rechazada; no se ejecutó.');
      await _loadPendingApprovals();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _approving = false);
    }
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
      await _ensureApprovalDevice();
      await _loadPendingApprovals();
      if (widget.initialApprovalId != null) {
        await _openInitialApprovalIfNeeded();
      }
      if (widget.initialApprovalId == null) {
        await _openInitialActionIfNeeded();
      }
    } catch (error) {
      if (mounted) setState(() { _error = _message(error); _loading = false; });
    }
  }

  Future<void> _openInitialApprovalIfNeeded() async {
    final id = widget.initialApprovalId;
    if (id == null || id.isEmpty || !mounted) return;
    Map<String, dynamic>? match;
    for (final item in _pendingApprovals) {
      if (item['approval_id'] == id) {
        match = item;
        break;
      }
    }
    if (match == null) {
      if (_pendingApprovals.isNotEmpty) {
        setState(() => _error = 'La aprobación ya no está pendiente, venció o no pertenece a este dispositivo. No se ejecutó nada.');
      }
      return;
    }
    if (_initialApprovalOpened) return;
    _initialApprovalOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reviewApproval(match!);
    });
  }

  Future<void> _openInitialActionIfNeeded() async {
    final toolkit = widget.initialToolkit;
    final slug = widget.initialToolSlug;
    if (_initialActionOpened || toolkit == null || slug == null) return;
    _initialActionOpened = true;
    await _loadTools(toolkit);
    if (!mounted) return;
    Map<String, dynamic>? tool;
    for (final item in _tools) {
      if (item['toolkit'] == toolkit && (item['slug'] ?? item['tool_slug']) == slug) {
        tool = item;
        break;
      }
    }
    if (tool == null) {
      setState(() => _error = 'La herramienta propuesta ya no aparece en la sesión conectada. No se preparó ninguna acción.');
      return;
    }
    final rawSchema = tool['input_parameters'];
    final schema = rawSchema is Map ? Map<String, dynamic>.from(rawSchema) : <String, dynamic>{};
    if (widget.initialArguments.keys.any((key) => !schema.containsKey(key))) {
      setState(() => _error = 'Los datos propuestos no coinciden con el esquema actual de Composio. No se preparó ninguna acción.');
      return;
    }
    final enriched = <String, dynamic>{
      ...tool,
      'name': widget.initialToolName ?? tool['name'] ?? slug,
    };
    await _prepareToolAction(toolkit, enriched, initialArguments: widget.initialArguments);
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

  bool _toolRequiresApproval(Map<String, dynamic> tool) {
    final slug = tool['slug'] as String? ?? tool['tool_slug'] as String? ?? '';
    final pieces = slug.split(RegExp(r'[_-]+')).where((part) => part.isNotEmpty).toList();
    final verb = pieces.length > 1 ? pieces[1].toUpperCase() : '';
    return !{'GET','LIST','QUERY','SEARCH','FIND','LOOKUP','READ','FETCH','DOWNLOAD','CHECK','VERIFY','INSPECT','VIEW','SHOW','RETRIEVE'}.contains(verb);
  }

  Future<void> _prepareToolAction(String toolkit, Map<String, dynamic> tool, {Map<String, dynamic> initialArguments = const {}}) async {
    final slug = tool['slug'] as String? ?? tool['tool_slug'] as String?;
    if (slug == null || !_toolRequiresApproval(tool)) return;
    final rawSchema = tool['input_parameters'];
    final schema = rawSchema is Map ? Map<String, dynamic>.from(rawSchema) : <String, dynamic>{};
    if (schema.length > 24) {
      setState(() => _error = 'Esta acción tiene demasiados campos para mostrarla de forma segura. No se preparó.');
      return;
    }
    final fields = <String, TextEditingController>{
      for (final key in schema.keys)
        key.toString(): TextEditingController(
          text: initialArguments.containsKey(key.toString())
              ? (initialArguments[key.toString()] is String
                  ? initialArguments[key.toString()] as String
                  : jsonEncode(initialArguments[key.toString()]))
              : '',
        ),
    };
    Map<String, dynamic>? arguments;
    final destructive = RegExp(r'(delete|remove|destroy|purge|revoke|ban|suspend|terminate|wipe|erase|borrar|eliminar|revocar)', caseSensitive: false)
        .hasMatch('$slug ${tool['name'] ?? ''}');
    try {
      arguments = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refreshDialog) => AlertDialog(
          title: Text(destructive ? 'Preparar posible borrado' : 'Preparar acción'),
          content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Servicio: $toolkit · Acción: ${tool['name'] ?? slug}'),
              const SizedBox(height: 8),
              Text(destructive
                ? 'Esta acción puede borrar o cambiar contenido. Primero se creará una solicitud pendiente; nada se ejecutará hasta que revises y apruebes los datos exactos.'
                : 'Completa los datos que Sara necesita. Esto solo prepara una solicitud; nada se ejecutará hasta que revises y apruebes los datos exactos.'),
              const SizedBox(height: 12),
              for (final entry in schema.entries)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: TextField(
                  controller: fields[entry.key.toString()],
                  minLines: entry.value is Map && (entry.value as Map)['type'] == 'string' ? 1 : 1,
                  maxLines: entry.value is Map && (entry.value as Map)['type'] == 'string' && ((entry.value as Map)['description'] as String? ?? '').length > 45 ? 3 : 1,
                  decoration: InputDecoration(
                    labelText: '${entry.key}${entry.value is Map && (entry.value as Map)['required'] == true ? ' (obligatorio)' : ''}',
                    helperText: entry.value is Map ? (entry.value as Map)['description'] as String? : null,
                    border: const OutlineInputBorder(),
                  ),
                )),
              if (schema.isEmpty) const Text('Esta herramienta no requiere argumentos adicionales.'),
            ],
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
            FilledButton(onPressed: () {
              final result = <String, dynamic>{};
              for (final entry in schema.entries) {
                final key = entry.key.toString();
                final raw = fields[key]?.text ?? '';
                final definition = entry.value is Map ? Map<String, dynamic>.from(entry.value as Map) : <String, dynamic>{};
                if (raw.trim().isEmpty) {
                  if (definition['required'] == true) {
                    setState(() => _error = 'Completa el campo obligatorio: $key');
                    return;
                  }
                  continue;
                }
                final type = definition['type'];
                try {
                  if (type == 'integer') {
                    result[key] = int.parse(raw.trim());
                  } else if (type == 'number') {
                    result[key] = num.parse(raw.trim());
                  } else if (type == 'boolean') {
                    result[key] = raw.trim().toLowerCase() == 'true';
                  } else if (type == 'array' || type == 'object') {
                    result[key] = jsonDecode(raw);
                  } else {
                    result[key] = raw;
                  }
                } catch (_) {
                  setState(() => _error = 'Revisa el formato de $key.');
                  return;
                }
              }
              Navigator.pop(dialogContext, result);
            }, child: const Text('Preparar para revisar')),
          ],
        )),
      );
    } finally {
      for (final controller in fields.values) { controller.dispose(); }
    }
    if (arguments == null) return;
    try {
      await _ensureApprovalDevice();
      setState(() { _approving = true; _error = null; });
      final result = await _request('/v1/integrations/composio/$toolkit/execute', method: 'POST', body: {'tool_slug': slug, 'arguments': arguments});
      if (result['status'] != 'waiting_approval' || result['requires_user_confirmation'] != true) {
        throw StateError('El servidor no creó una solicitud de aprobación; no continúes.');
      }
      if (mounted) setState(() => _notice = 'Solicitud preparada. Revísala en “Acciones que esperan tu aprobación”; todavía no se ejecutó.');
      await _loadPendingApprovals();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _approving = false);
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
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(child: Text('Acciones que esperan tu aprobación', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              IconButton(tooltip: 'Actualizar aprobaciones', onPressed: _approving ? null : _loadPendingApprovals, icon: const Icon(Icons.refresh)),
            ]),
            if (_pendingApprovals.isEmpty)
              const Text('No hay acciones pendientes. Sara no debe ejecutar cambios ni borrados si no aparecen aquí para revisión.'),
            for (final approval in _pendingApprovals)
              Card(child: ListTile(
                leading: Icon(approval['risk'] == 'destructive' ? Icons.warning_amber_rounded : Icons.pending_actions, color: approval['risk'] == 'destructive' ? Colors.orange : null),
                title: Text('${approval['toolkit'] ?? 'Composio'} · ${approval['tool_slug'] ?? 'Acción'}'),
                subtitle: Text(approval['risk'] == 'destructive' ? 'Puede borrar o cambiar contenido' : 'Revisa los datos antes de ejecutar'),
                trailing: FilledButton.tonal(onPressed: _approving ? null : () => _reviewApproval(approval), child: const Text('Revisar')),
              )),
            if (_approving) const LinearProgressIndicator(),
            if (_selectedToolkit != null) ...[
              const SizedBox(height: 12),
              Text('Herramientas · $_selectedToolkit', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              for (final tool in _tools.where((item) => item['toolkit'] == _selectedToolkit))
                Card(child: ListTile(
                  title: Text(tool['name'] as String? ?? tool['slug'] as String? ?? 'Herramienta'),
                  subtitle: Text(tool['slug'] as String? ?? ''),
                  trailing: _toolRequiresApproval(tool)
                      ? FilledButton.tonal(onPressed: _approving ? null : () => _prepareToolAction(_selectedToolkit!, tool), child: const Text('Preparar'))
                      : const Chip(label: Text('Solo lectura')),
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


/// Keeps confirmation text inside the dialog state without an externally
/// disposed controller surviving the route's reverse animation.
class _ComposioDestructiveConfirmationDialog extends StatelessWidget {
  const _ComposioDestructiveConfirmationDialog({
    required this.toolSlug,
    required this.toolkit,
    required this.destructive,
  });

  final String toolSlug;
  final String toolkit;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    var confirmation = '';
    return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text(destructive
                ? '¿Aprobar esta acción de YouTube?'
                : '¿Ejecutar esta acción?'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(destructive
                      ? 'Vas a permitir que Sara ejecute una sola vez $toolSlug en $toolkit con los datos exactos que revisaste. Si puede borrar contenido, puede ser irreversible.'
                      : 'Vas a permitir que Sara ejecute una sola vez $toolSlug en $toolkit con los datos que acabas de revisar.'),
                  if (destructive) ...[
                    const SizedBox(height: 14),
                    const Text('Para confirmar un borrado, escribe exactamente CONFIRMO.'),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('composio-destructive-confirmation'),
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (value) => setDialogState(() => confirmation = value),
                      decoration: const InputDecoration(
                        labelText: 'Escribe CONFIRMO',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                key: const ValueKey('composio-destructive-confirm-button'),
                onPressed: destructive
                    ? (confirmation == 'CONFIRMO'
                        ? () => Navigator.pop(context, true)
                        : null)
                    : () => Navigator.pop(context, true),
                child: const Text('Sí, aprobar una vez'),
              ),
            ],
          );
        },
      );
  }
}