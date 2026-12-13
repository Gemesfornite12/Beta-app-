import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Credential settings shared by Sara on Android and iOS.
/// Secrets are submitted to the authenticated Worker and are never stored locally.
class SaraWebCredentialsScreen extends StatefulWidget {
  const SaraWebCredentialsScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.externalUrlLauncher,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final Future<bool> Function(Uri uri)? externalUrlLauncher;

  static const String apiBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  @override
  State<SaraWebCredentialsScreen> createState() => _SaraWebCredentialsScreenState();
}

class _SaraWebCredentialsScreenState extends State<SaraWebCredentialsScreen> {
  // Official public API base URLs for common providers. Custom providers remain supported below.
  static const Map<String, String> _providerCatalog = {
    'OpenAI': 'https://api.openai.com/v1',
    'Anthropic': 'https://api.anthropic.com/v1',
    'Google Gemini': 'https://generativelanguage.googleapis.com/v1beta',
    'GitHub': 'https://api.github.com',
    'GitLab': 'https://gitlab.com/api/v4',
    'Cloudflare': 'https://api.cloudflare.com/client/v4',
    'Microsoft Graph': 'https://graph.microsoft.com/v1.0',
    'Slack': 'https://slack.com/api',
    'Discord': 'https://discord.com/api/v10',
    'Telegram Bot API': 'https://api.telegram.org',
    'Stripe': 'https://api.stripe.com/v1',
    'PayPal': 'https://api-m.paypal.com',
    'Notion': 'https://api.notion.com/v1',
    'Trello': 'https://api.trello.com/1',
    'Firebase Firestore': 'https://firestore.googleapis.com/v1',
  };

  String? _selectedProvider;


  String? _composioBusyToolkit;
  final Map<String, int> _composioToolCounts = {};

  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraWebCredentialsScreen.apiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();

  final _websiteForm = GlobalKey<FormState>();
  final _apiForm = GlobalKey<FormState>();
  final _siteLabel = TextEditingController();
  final _siteUrl = TextEditingController();
  final _siteUser = TextEditingController();
  final _sitePassword = TextEditingController();
  final _apiName = TextEditingController();
  final _apiUrl = TextEditingController();
  final _apiSecret = TextEditingController();
  final _requestProviderName = TextEditingController();
  final _requestPurpose = TextEditingController();
  final _connectionService = TextEditingController();
  final _connectionGoal = TextEditingController();
  final _composioSearch = TextEditingController();
  final _customMcpForm = GlobalKey<FormState>();
  final _customMcpName = TextEditingController();
  final _customMcpUrl = TextEditingController();
  final _customMcpHeader = TextEditingController(text: 'Authorization');
  final _customMcpDiscoveryUrl = TextEditingController();
  String _customMcpAuthMode = 'NO_AUTH';
  String _customMcpHeaderPrefix = 'Bearer';
  bool _savingCustomMcp = false;
  List<Map<String, dynamic>> _composioSearchResults = [];
  bool _composioSearching = false;
  String? _composioNextCursor;
  int? _composioTotalItems;

  String _authType = 'bearer';
  bool _loading = false;
  bool _savingSite = false;
  bool _savingApi = false;
  bool _sendingProviderRequest = false;
  bool _askingSaraToConnect = false;
  String? _error;
  List<Map<String, dynamic>> _sites = [];
  List<Map<String, dynamic>> _apis = [];
  List<Map<String, dynamic>> _providerRequests = [];
  Map<String, String> _approvedProviders = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _siteLabel.dispose();
    _siteUrl.dispose();
    _siteUser.dispose();
    _sitePassword.dispose();
    _apiName.dispose();
    _apiUrl.dispose();
    _apiSecret.dispose();
    _requestProviderName.dispose();
    _requestPurpose.dispose();
    _connectionService.dispose();
    _connectionGoal.dispose();
    _composioSearch.dispose();
    _customMcpName.dispose();
    _customMcpUrl.dispose();
    _customMcpHeader.dispose();
    _customMcpDiscoveryUrl.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para administrar credenciales.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (_baseUri.scheme != 'https' ||
        !const {'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'}.contains(_baseUri.host) ||
        _baseUri.port != 443 ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('Solo se permiten los Workers oficiales de Staging o Production.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    late http.Response response;
    if (method == 'POST') {
      response = await _client.post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 30));
    } else if (method == 'DELETE') {
      response = await _client.delete(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
    } else {
      response = await _client.get(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('El servidor devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('Error: $code (${response.statusCode}).');
    }
    return decoded;
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _request('/v1/credentials'),
        _request('/v1/integrations/api'),
        _request('/v1/integrations/api-providers'),
      ]);
      // Keep the rest of the credential screen usable against older Worker versions
      // (including Production) until the approval API is rolled out there.
      Map<String, dynamic> requestResult;
      try {
        requestResult = await _request('/v1/integrations/discovery-requests');
      } catch (error) {
        if (!error.toString().contains('(404)')) rethrow;
        requestResult = {'requests': <dynamic>[]};
      }
      final siteRows = results[0]['credentials'];
      final apiRows = results[1]['integrations'];
      final providerRows = results[2]['providers'];
      final requestRows = requestResult['requests'];
      if (siteRows is! List || apiRows is! List || providerRows is! List || requestRows is! List) {
        throw StateError('El servidor devolvió listas inválidas.');
      }
      if (!mounted) return;
      setState(() {
        _sites = siteRows.whereType<Map<String, dynamic>>().toList();
        _apis = apiRows.whereType<Map<String, dynamic>>().toList();
        _providerRequests = requestRows.whereType<Map<String, dynamic>>().toList();
        _approvedProviders = {
          for (final row in providerRows.whereType<Map<String, dynamic>>())
            if (row['provider_name'] is String && row['host'] is String)
              row['provider_name'] as String: 'https://${row['host']}',
        };
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }



  Future<void> _searchComposioCatalog({String? cursor}) async {
    if (_composioSearching) return;
    final query = _composioSearch.text.trim();
    if (query.length > 80) {
      _notice('La búsqueda debe tener 80 caracteres o menos.');
      return;
    }
    final append = cursor != null;
    setState(() {
      _composioSearching = true;
      _error = null;
      if (!append) {
        _composioSearchResults = [];
        _composioNextCursor = null;
        _composioTotalItems = null;
      }
    });
    try {
      final params = <String, String>{'limit': '100'};
      if (query.isNotEmpty) params['search'] = query;
      if (cursor != null) params['cursor'] = cursor;
      final path = Uri(path: '/v1/integrations/composio/toolkits', queryParameters: params).toString();
      final result = await _request(path);
      final items = result['items'];
      if (items is! List) throw StateError('El catálogo de Composio devolvió una respuesta inválida.');
      final page = items.whereType<Map<String, dynamic>>()
          .where((item) => item['slug'] is String &&
              RegExp(r'^[a-z0-9_]{2,64}

  Widget _composioCatalogSearchPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Buscar plataformas en todo Composio',
          key: ValueKey('credentials-composio-search-heading'),
          style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      const Text('Busca en el catálogo de Composio para encontrar otros servicios compatibles, sin crear una integración independiente.',
          style: TextStyle(color: Colors.white60, fontSize: 12)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(
          key: const ValueKey('credentials-composio-search'),
          controller: _composioSearch,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _searchComposioCatalog(),
          decoration: const InputDecoration(
            labelText: 'Nombre de la plataforma',
            hintText: 'Ej. Google Drive, Trello, Asana…',
            border: OutlineInputBorder(),
          ),
        )),
        const SizedBox(width: 8),
        IconButton.filled(
          key: const ValueKey('credentials-composio-search-button'),
          tooltip: 'Buscar conectores',
          onPressed: _composioSearching ? null : _searchComposioCatalog,
          icon: _composioSearching
              ? const SizedBox.square(dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.search),
        ),
      ]),
      if (_composioTotalItems != null) ...[
        const SizedBox(height: 6),
        Text('${_composioSearchResults.length} de $_composioTotalItems plataformas encontradas',
            key: const ValueKey('credentials-composio-result-count'),
            style: const TextStyle(color: Colors.white60, fontSize: 12)),
      ],
      if (_composioSearchResults.isNotEmpty) ...[
        const SizedBox(height: 8),
        ..._composioSearchResults.map((item) {
          final toolkit = item['slug'] as String;
          final name = item['name'] as String? ?? toolkit;
          final description = item['description'] as String? ?? '';
          final count = item['tools_count'];
          final busy = _composioBusyToolkit == toolkit;
          final managed = item['managed_auth'] is List &&
              (item['managed_auth'] as List).isNotEmpty;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(name),
            subtitle: Text([
              if (description.isNotEmpty) description,
              if (count is num) '$count herramientas',
              managed ? 'OAuth administrado disponible' : 'Puede requerir configuración de autenticación',
            ].join(' · ')),
            trailing: FilledButton.tonal(
              onPressed: _composioBusyToolkit == null
                  ? () => _connectComposio(toolkit) : null,
              child: busy
                  ? const SizedBox.square(dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Conectar'),
            ),
          );
        }),
      ] else if (!_composioSearching && _composioSearch.text.trim().isNotEmpty) ...[
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('No hay resultados para esa búsqueda.',
              style: TextStyle(color: Colors.white60)),
        ),
      ],
      if (_composioNextCursor != null) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('credentials-composio-load-more'),
          onPressed: _composioSearching ? null : () => _searchComposioCatalog(cursor: _composioNextCursor),
          icon: const Icon(Icons.expand_more),
          label: const Text('Cargar más plataformas'),
        ),
      ],
    ],
  );

  Future<void> _connectComposio(String toolkit) async {
    if (_composioBusyToolkit != null) return;
    setState(() { _composioBusyToolkit = toolkit; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/$toolkit/connect',
          method: 'POST', body: const {});
      final redirectText = result['redirect_url'];
      if (redirectText is! String) throw StateError('El servidor no devolvió el enlace seguro de autorización.');
      final redirect = Uri.tryParse(redirectText);
      if (redirect == null || redirect.scheme != 'https' ||
          !const {'app.composio.dev', 'connect.composio.dev'}.contains(redirect.host) ||
          redirect.userInfo.isNotEmpty) {
        throw StateError('El enlace de autorización no pasó la validación de seguridad.');
      }
      final opened = await launchUrl(redirect, mode: LaunchMode.externalApplication);
      if (!opened) throw StateError('No se pudo abrir el navegador para autorizar la cuenta.');
      if (mounted) _notice('Autoriza la cuenta en Composio. Después vuelve a Sara y pulsa “Actualizar herramientas”.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _composioBusyToolkit = null);
    }
  }

  Future<void> _refreshComposioTools(String toolkit) async {
    if (_composioBusyToolkit != null) return;
    setState(() { _composioBusyToolkit = toolkit; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/$toolkit/tools');
      final items = result['items'];
      if (items is! List) throw StateError('El servidor devolvió un catálogo de herramientas inválido.');
      final count = items.whereType<Map<String, dynamic>>().length;
      if (mounted) {
        setState(() => _composioToolCounts[toolkit] = count);
        final match = _composioSearchResults.where((item) => item['slug'] == toolkit);
        final name = match.isEmpty ? toolkit : (match.first['name'] as String? ?? toolkit);
        _notice('Se encontraron $count herramientas disponibles para $name.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _composioBusyToolkit = null);
    }
  }

  Future<void> _registerCustomMcp() async {
    if (!_customMcpForm.currentState!.validate() || _savingCustomMcp) return;
    setState(() { _savingCustomMcp = true; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/custom-mcp', method: 'POST', body: {
        'name': _customMcpName.text.trim(),
        'mcp_url': _customMcpUrl.text.trim(),
        'auth_mode': _customMcpAuthMode,
        if (_customMcpAuthMode == 'API_KEY') ...{
          'header_name': _customMcpHeader.text.trim(),
          'header_prefix': _customMcpHeaderPrefix == 'Ninguno' ? '' : _customMcpHeaderPrefix,
        },
        if (_customMcpAuthMode == 'DCR_OAUTH') 'discovery_url': _customMcpDiscoveryUrl.text.trim(),
      });
      final slug = result['toolkit'];
      final redirectText = result['redirect_url'];
      if (redirectText is String) {
        final redirect = Uri.tryParse(redirectText);
        if (redirect == null || redirect.scheme != 'https' ||
            !const {'app.composio.dev', 'connect.composio.dev'}.contains(redirect.host) ||
            redirect.userInfo.isNotEmpty) {
          throw StateError('El enlace de autorización del servidor MCP no pasó la validación de seguridad.');
        }
        final opened = widget.externalUrlLauncher != null
            ? await widget.externalUrlLauncher!(redirect)
            : await launchUrl(redirect, mode: LaunchMode.externalApplication);
        if (!opened) throw StateError('No se pudo abrir el flujo de autenticación de Composio.');
        if (mounted) _notice('Servidor $slug registrado para tu cuenta. Autoriza el acceso en Composio; aún no lo marcaré conectado hasta verificarlo.');
      } else if (result['tools_status'] == 'available' && result['tools_count'] is num) {
        if (mounted) _notice('Servidor $slug registrado y comprobado: Composio encontró ${result['tools_count']} herramientas.');
      } else {
        if (mounted) _notice('Servidor $slug registrado en Composio, pero todavía no pude verificar la lista de herramientas.');
      }
      if (mounted) setState(() {
        _customMcpName.clear();
        _customMcpUrl.clear();
        _customMcpDiscoveryUrl.clear();
      });
    } catch (error) {
      final message = error.toString().replaceFirst('Bad state: ', '');
      if (mounted) setState(() => _error = message.contains('composio_permission_or_plan_required')
          ? 'Composio requiere un plan compatible con servidores MCP privados por usuario. No cambié el plan ni hice ningún pago.'
          : message);
    } finally {
      if (mounted) setState(() => _savingCustomMcp = false);
    }
  }

  Widget _customMcpRegistrationPanel() => ExpansionTile(
    key: const ValueKey('custom-mcp-panel'),
    initiallyExpanded: true,
    leading: const Icon(Icons.add_link),
    title: const Text('Añadir servidor MCP personalizado'),
    subtitle: const Text('Sin elegir un proveedor fijo · Composio'),
    childrenPadding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
    children: [
      const Align(alignment: Alignment.centerLeft, child: Text(
        'Necesitas la URL HTTPS pública del MCP. No pongas claves ni tokens dentro de la URL. Si requiere autenticación, Composio abre su flujo seguro; no escribas secretos en el chat.',
        style: TextStyle(color: Colors.white70, height: 1.4),
      )),
      const SizedBox(height: 10),
      Form(key: _customMcpForm, child: Column(children: [
        TextFormField(
          key: const ValueKey('custom-mcp-name'), controller: _customMcpName,
          decoration: _field('Nombre del servidor', hint: 'Mis herramientas'),
          validator: (value) => value == null || value.trim().length < 4 || value.trim().length > 30
              ? 'Usa un nombre de 4 a 30 caracteres.' : null,
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: const ValueKey('custom-mcp-url'), controller: _customMcpUrl,
          decoration: _field('URL del servidor MCP', hint: 'https://mcp.ejemplo.com/mcp'),
          keyboardType: TextInputType.url, validator: _https,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('custom-mcp-auth-mode'), value: _customMcpAuthMode,
          decoration: _field('Método de autenticación'),
          items: const [
            DropdownMenuItem(value: 'NO_AUTH', child: Text('Sin autenticación')),
            DropdownMenuItem(value: 'API_KEY', child: Text('API Key (Composio la solicitará)')),
            DropdownMenuItem(value: 'DCR_OAUTH', child: Text('OAuth con registro dinámico (DCR)')),
          ],
          onChanged: (value) { if (value != null) setState(() => _customMcpAuthMode = value); },
        ),
        if (_customMcpAuthMode == 'API_KEY') ...[
          const SizedBox(height: 8),
          TextFormField(
            key: const ValueKey('custom-mcp-header'), controller: _customMcpHeader,
            decoration: _field('Encabezado de API Key', hint: 'Authorization o X-API-Key'),
            validator: (value) => value == null || value.trim().isEmpty ? 'Indica el encabezado que espera tu servidor.' : null,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey('custom-mcp-header-prefix'), value: _customMcpHeaderPrefix,
            decoration: _field('Prefijo del encabezado'),
            items: const ['Bearer', 'Token', 'ApiKey', 'Ninguno'].map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
            onChanged: (value) { if (value != null) setState(() => _customMcpHeaderPrefix = value); },
          ),
        ],
        if (_customMcpAuthMode == 'DCR_OAUTH') ...[
          const SizedBox(height: 8),
          TextFormField(
            key: const ValueKey('custom-mcp-discovery-url'), controller: _customMcpDiscoveryUrl,
            decoration: _field('URL de descubrimiento OAuth', hint: 'https://ejemplo.com/.well-known/oauth-authorization-server'),
            keyboardType: TextInputType.url, validator: _https,
          ),
        ],
        const SizedBox(height: 8),
        const Text('La autenticación privada por usuario puede requerir un plan Composio Pro. No se cambia ningún plan ni se cobra nada desde esta pantalla.',
            style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.4)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          key: const ValueKey('custom-mcp-register'),
          onPressed: _savingCustomMcp ? null : _registerCustomMcp,
          icon: _savingCustomMcp ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link),
          label: const Text('Registrar servidor MCP'),
        )),
      ])),
    ],
  );

  Widget _composioIntegrationsPanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.hub_outlined),
          const SizedBox(width: 8),
          const Expanded(child: Text('Motor compartido de integraciones',
              style: TextStyle(fontWeight: FontWeight.w700))),
          const Chip(label: Text('Composio')),
        ]),
        const SizedBox(height: 6),
        const Text(
          'Conecta tus cuentas una sola vez. Sara utiliza el mismo motor para descubrir y consultar las herramientas autorizadas; cada plataforma requiere tu autorización.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        const SizedBox(height: 10),
        _composioCatalogSearchPanel(),
        const Divider(),
        _customMcpRegistrationPanel(),
        const SizedBox(height: 8),
        const Text(
          'Los servidores MCP personalizados se registran privados para tu usuario. Composio sincroniza sus herramientas; antes de usar cualquier acción que modifique datos, Sara debe pedir aprobación.',
          style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.4),
        ),
      ]),
    ),
  );

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Este campo es obligatorio.' : null;

  String? _https(String? value) {
    final uri = value == null ? null : Uri.tryParse(value.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return 'Introduce una dirección HTTPS válida.';
    }
    return null;
  }

  Future<void> _saveSite() async {
    if (!_websiteForm.currentState!.validate() || _savingSite) return;
    setState(() { _savingSite = true; _error = null; });
    try {
      await _request('/v1/credentials', method: 'POST', body: {
        'label': _siteLabel.text.trim(),
        'website_url': _siteUrl.text.trim(),
        'username': _siteUser.text.trim(),
        'password': _sitePassword.text,
      });
      _siteLabel.clear();
      _siteUrl.clear();
      _siteUser.clear();
      _sitePassword.clear();
      await _refresh();
      if (mounted) _notice('Credenciales web guardadas cifradas.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _savingSite = false);
    }
  }

  bool _isApiHostApproved(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return false;
    return _approvedProviders.values.any((approved) {
      final approvedUri = Uri.tryParse(approved);
      return approvedUri != null && approvedUri.host.toLowerCase() == uri.host.toLowerCase();
    });
  }

  Future<void> _saveApi() async {
    if (!_apiForm.currentState!.validate() || _savingApi) return;
    if (!_isApiHostApproved(_apiUrl.text)) {
      _notice('Este dominio no está autorizado todavía. No se envió ni guardó la clave API. Solicita al administrador que lo incluya en la lista permitida.');
      return;
    }
    setState(() { _savingApi = true; _error = null; });
    try {
      final result = await _request('/v1/integrations/api', method: 'POST', body: {
        'name': _apiName.text.trim(),
        'base_url': _apiUrl.text.trim(),
        'auth_type': _authType,
        'secret': _authType == 'none' ? '' : _apiSecret.text,
      });
      _apiSecret.clear();
      await _refresh();
      if (result['authorization_required'] == true) {
        if (mounted) _notice('Dominio pendiente de autorización del administrador. La clave API no se guardó.');
      } else {
        _apiName.clear();
        _apiUrl.clear();
        if (mounted) _notice('API guardada. La credencial se cifra en el servidor.');
      }
    } catch (error) {
      final message = error.toString().replaceFirst('Bad state: ', '');
      if (mounted) {
        setState(() => _error = message.contains('api_connector_host_not_allowlisted')
            ? 'Este dominio aún no está aprobado. No se guardó ninguna clave. Vuelve a pulsar Guardar para enviar la solicitud al administrador.'
            : message);
      }
    } finally {
      if (mounted) setState(() => _savingApi = false);
    }
  }


  Future<void> _submitProviderRequest() async {
    final name = _requestProviderName.text.trim();
    final purpose = _requestPurpose.text.trim();
    if (name.isEmpty || name.length > 80 || purpose.isEmpty || purpose.length > 500) {
      _notice('Escribe el nombre del servicio y qué necesitas hacer con él.');
      return;
    }
    await _sendConnectionRequest(name, purpose);
    if (mounted) {
      _requestProviderName.clear();
      _requestPurpose.clear();
    }
  }

  Future<void> _sendConnectionRequest(String service, String purpose) async {
    if (_sendingProviderRequest) return;
    setState(() { _sendingProviderRequest = true; _error = null; });
    try {
      await _request('/v1/integrations/discovery-requests', method: 'POST', body: {
        'provider_name': service,
        'purpose': purpose,
      });
      await _refresh();
      if (mounted) _notice('Solicitud enviada. Sara y el administrador revisarán cómo conectar $service.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sendingProviderRequest = false);
    }
  }

  Future<void> _askSaraToConnect() async {
    final service = _connectionService.text.trim();
    final goal = _connectionGoal.text.trim();
    if (service.isEmpty || service.length > 100 || goal.isEmpty || goal.length > 500) {
      _notice('Escribe el nombre de la herramienta y qué quieres hacer con ella.');
      return;
    }
    if (_askingSaraToConnect) return;
    setState(() { _askingSaraToConnect = true; _error = null; });
    try {
      final result = await _request('/v1/chat', method: 'POST', body: {
        'prompt': [
          'Quiero conectar $service con Sara para este objetivo: $goal.',
          'Actúa como una guía de integraciones para una persona sin conocimientos técnicos.',
          'Investiga primero la documentación oficial actual del servicio y usa búsqueda web si está disponible.',
          'Explica en español sencillo, con pasos numerados y acciones concretas en la pantalla que la persona debe abrir y el botón que debe pulsar.',
          'Comprueba si existe un conector oficial disponible en Sara antes de proponer una integración nueva.',
          'Si no existe, explica la opción realista más sencilla entre OAuth oficial, MCP o API oficial; distingue claramente lo que Sara ya puede hacer de lo que todavía requiere desarrollo o aprobación del administrador.',
          'No inventes conectores, URLs, endpoints, permisos ni capacidades. Incluye enlaces oficiales cuando existan.',
          'No afirmes que la herramienta quedó conectada: esta solicitud solo pide orientación y no autoriza cambios ni acciones externas.',
          'Nunca solicites contraseñas, códigos de verificación, tokens ni claves secretas en el chat. Si se necesita un secreto, explica que debe introducirse únicamente en un formulario seguro de la aplicación.',
          'Evita pedir al usuario que conozca una URL base, JSON, código o configuración técnica. Si falta un dato, haz una sola pregunta sencilla.',
          'Termina indicando qué paso puede realizar ahora y qué parte requiere aprobación o implementación.',
        ].join('\\n'),
        'web_search': true,
      });
      final answer = result['answer'];
      if (answer is! String || answer.trim().isEmpty) {
        throw StateError('Sara no devolvió una guía para esta herramienta.');
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Guía para conectar $service'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(child: SelectableText(answer)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cerrar'),
            ),
            FilledButton.icon(
              onPressed: _sendingProviderRequest ? null : () async {
                Navigator.of(dialogContext).pop();
                await _sendConnectionRequest(service, goal);
              },
              icon: const Icon(Icons.add_link),
              label: const Text('Solicitar esta integración'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _askingSaraToConnect = false);
    }
  }

  Widget _connectionGuidePanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('Conecta cualquier herramienta con Sara',
              style: TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        const Text(
          'Dinos qué servicio quieres conectar y para qué. Sara intentará localizar la documentación oficial y te explicará cómo hacerlo paso a paso, sin pedirte que conozcas APIs ni direcciones técnicas.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('connection-service'),
          controller: _connectionService,
          textInputAction: TextInputAction.next,
          decoration: _field('¿Qué herramienta quieres conectar?', hint: 'Ej. Spotify, Trello o Dropbox'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('connection-goal'),
          controller: _connectionGoal,
          minLines: 2,
          maxLines: 3,
          decoration: _field('¿Qué quieres que Sara haga con ella?',
              hint: 'Ej. consultar mis listas y organizar mis tareas'),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _askingSaraToConnect ? null : _askSaraToConnect,
            icon: _askingSaraToConnect
                ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.integration_instructions),
            label: Text(_askingSaraToConnect ? 'Preparando guía…' : 'Pedir a Sara una guía paso a paso'),
          ),
        ),
      ]),
    ),
  );

  Widget _providerRequestsPanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Solicitudes de integración', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Solicitar un proveedor nuevo', style: TextStyle(fontWeight: FontWeight.w700)),
        const Text('Solo necesitas el nombre del servicio y lo que quieres hacer. Sara investigará la documentación; no necesitas conocer una URL ni introducir claves.',
            style: TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('provider-request-name'),
          controller: _requestProviderName,
          decoration: _field('¿Qué herramienta quieres conectar?', hint: 'Ej. Spotify o Trello'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('provider-request-purpose'),
          controller: _requestPurpose,
          decoration: _field('¿Qué quieres que Sara haga con ella?'),
          maxLines: 3,
          maxLength: 500,
        ),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: _sendingProviderRequest ? null : _submitProviderRequest,
          icon: _sendingProviderRequest
            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.outgoing_mail),
          label: const Text('Solicitar nueva integración'),
        )),
        const Divider(height: 24),
        const Text('Mis solicitudes', style: TextStyle(fontWeight: FontWeight.w700)),
        if (_providerRequests.isEmpty)
          const Text('Todavía no has enviado solicitudes.', style: TextStyle(color: Colors.white60))
        else
          ..._providerRequests.map((request) {
            final status = request['status'] as String? ?? 'pending';
            final label = status == 'in_review' ? 'En revisión técnica' : status == 'rejected' ? 'Rechazada' : 'Pendiente';
            final icon = status == 'approved' ? Icons.verified : status == 'rejected' ? Icons.cancel_outlined : Icons.hourglass_top;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Text(request['provider_name'] as String? ?? 'Proveedor'),
              subtitle: Text('$label${request['review_note'] is String ? ' · ${request['review_note']}' : ''}'),
            );
          }),
      ]),
    ),
  );

  Future<void> _delete(String path, String label) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar credencial'),
        content: Text('¿Eliminar $label? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _request(path, method: 'DELETE');
      await _refresh();
      if (mounted) _notice('Credencial eliminada.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }


  Widget _approvedApiProvidersPanel() {
    final entries = _approvedProviders.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lista permanente de APIs aprobadas',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const Text('Estos dominios están autorizados por el administrador y se conservan en el servidor.',
                style: TextStyle(color: Colors.white60, fontSize: 12)),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Todavía no hay proveedores aprobados.',
                    style: TextStyle(color: Colors.white60)),
              )
            else
              ...entries.map((entry) => ListTile(
                key: ValueKey('approved-api-${entry.key}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.verified, color: Colors.greenAccent),
                title: Text(entry.key),
                subtitle: Text(entry.value),
                trailing: const Text('Aprobada'),
              )),
          ],
        ),
      ),
    );
  }

  void _notice(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  InputDecoration _field(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  Widget _heading(String title, IconData icon) => Row(children: [
    Icon(icon, color: Theme.of(context).colorScheme.primary),
    const SizedBox(width: 8),
    Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
  ]);

  Widget _savedList(
    String title,
    String empty,
    List<Map<String, dynamic>> rows,
    String nameKey,
    String detailKey,
    String routePrefix,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (_loading && rows.isEmpty) const LinearProgressIndicator()
        else if (rows.isEmpty) Text(empty, style: const TextStyle(color: Colors.white60))
        else ...rows.map((item) {
          final id = item['id'] as String? ?? '';
          final name = item[nameKey] as String? ?? 'Sin nombre';
          final detail = item[detailKey] as String? ?? '';
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.verified_user_outlined),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
              tooltip: 'Eliminar',
              icon: const Icon(Icons.delete_outline),
              onPressed: id.isEmpty ? null : () => _delete('$routePrefix/$id', name),
            ),
          );
        }),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('API web y credenciales'),
      actions: [
        IconButton(tooltip: 'Actualizar', onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh)),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
          'Conecta páginas web y servicios API a Sara. Las claves se cifran en el servidor y no se muestran al volver a abrir esta pantalla.',
          style: TextStyle(height: 1.45),
        ),
        _composioIntegrationsPanel(),
        const SizedBox(height: 16),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
            child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
          ),
        ],
        const SizedBox(height: 16),
        _connectionGuidePanel(),
        const SizedBox(height: 20),
        _heading('Credenciales de página web', Icons.language),
        const SizedBox(height: 10),
        Form(
          key: _websiteForm,
          child: Column(children: [
            TextFormField(controller: _siteLabel, decoration: _field('Nombre del sitio'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: _siteUrl, decoration: _field('Página web', hint: 'https://ejemplo.com'), keyboardType: TextInputType.url, validator: _https),
            const SizedBox(height: 10),
            TextFormField(controller: _siteUser, decoration: _field('Usuario o correo'), validator: _required, autofillHints: const [AutofillHints.username]),
            const SizedBox(height: 10),
            TextFormField(controller: _sitePassword, decoration: _field('Contraseña'), obscureText: true, validator: _required, autofillHints: const [AutofillHints.password]),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _savingSite ? null : _saveSite,
              icon: _savingSite ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.lock_outline),
              label: const Text('Guardar credenciales web'),
            )),
          ]),
        ),
        const SizedBox(height: 10),
        _savedList('Páginas guardadas', 'Todavía no hay credenciales web.', _sites, 'label', 'origin', '/v1/credentials'),
        const SizedBox(height: 24),
        _heading('Credenciales de API', Icons.api),
        const SizedBox(height: 10),
        Form(
          key: _apiForm,
          child: Column(children: [
            DropdownButtonFormField<String>(
              value: _selectedProvider,
              decoration: _field('Proveedor API (atajos; otras plataformas se buscan en Composio)'),
              isExpanded: true,
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('API personalizada')),
                ...{..._providerCatalog.keys, ..._approvedProviders.keys}.map((provider) => DropdownMenuItem<String>(
                  value: provider,
                  child: Text(provider),
                )),
              ],
              onChanged: (provider) {
                setState(() {
                  _selectedProvider = provider;
                  if (provider != null) {
                    _apiName.text = provider;
                    _apiUrl.text = _providerCatalog[provider] ?? _approvedProviders[provider] ?? ''; 
                  }
                });
              },
            ),
            const SizedBox(height: 10),
            TextFormField(key: const ValueKey('api-name'), controller: _apiName, decoration: _field('Nombre de la API'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(
              key: const ValueKey('api-base-url'),
              controller: _apiUrl,
              decoration: _field('Dirección base', hint: 'https://api.ejemplo.com'),
              keyboardType: TextInputType.url,
              validator: _https,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _authType,
              decoration: _field('Autenticación'),
              items: const [
                DropdownMenuItem(value: 'bearer', child: Text('Bearer token')),
                DropdownMenuItem(value: 'api_key', child: Text('API Key')),
                DropdownMenuItem(value: 'none', child: Text('Sin autenticación')),
              ],
              onChanged: (value) { if (value != null) setState(() => _authType = value); },
            ),
            if (_authType != 'none') ...[
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('api-secret'),
                controller: _apiSecret,
                decoration: _field(_authType == 'api_key' ? 'API Key' : 'Bearer token'),
                obscureText: true,
                validator: (value) => _isApiHostApproved(_apiUrl.text) ? _required(value) : null,
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _savingApi ? null : _saveApi,
              icon: _savingApi ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.key),
              label: Text(_isApiHostApproved(_apiUrl.text)
                ? 'Guardar credenciales API'
                : 'Dominio no autorizado'),
            )),
          ]),
        ),
        const SizedBox(height: 10),
        _savedList('APIs guardadas', 'Todavía no hay conectores API.', _apis, 'name', 'base_url', '/v1/integrations/api'),
        const SizedBox(height: 12),
        _approvedApiProvidersPanel(),
        const SizedBox(height: 18),
        _providerRequestsPanel(),
        const SizedBox(height: 18),
        const Text(
          'Las claves API se cifran en el servidor y solo se aceptan dominios autorizados por el administrador. Las operaciones que modifican datos requieren aprobación individual. Guardar una credencial web no significa que Sara ya pueda iniciar sesión automáticamente.',
          style: TextStyle(fontSize: 12, height: 1.45, color: Colors.white70),
        ),
      ]),
    ),
  );
}
).hasMatch(item['slug'] as String))
          .toList();
      final next = result['next_cursor'];
      if (next != null && (next is! String || next.length > 512)) {
        throw StateError('El catálogo devolvió un cursor inválido.');
      }
      final total = result['total_items'];
      if (total != null && total is! num) throw StateError('El catálogo devolvió un total inválido.');
      if (mounted) {
        setState(() {
          final combined = append ? [..._composioSearchResults, ...page] : page;
          final seen = <String>{};
          _composioSearchResults = combined.where((item) => seen.add(item['slug'] as String)).toList();
          _composioNextCursor = next as String?;
          _composioTotalItems = total is num ? total.toInt() : null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _composioSearching = false);
    }
  }

  Widget _composioCatalogSearchPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Buscar más plataformas',
          style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      const Text('Busca en el catálogo de Composio para encontrar otros servicios compatibles, sin crear una integración independiente.',
          style: TextStyle(color: Colors.white60, fontSize: 12)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(
          controller: _composioSearch,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _searchComposioCatalog(),
          decoration: const InputDecoration(
            labelText: 'Nombre de la plataforma',
            hintText: 'Ej. Google Drive, Trello, Asana…',
            border: OutlineInputBorder(),
          ),
        )),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: 'Buscar conectores',
          onPressed: _composioSearching ? null : _searchComposioCatalog,
          icon: _composioSearching
              ? const SizedBox.square(dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.search),
        ),
      ]),
      if (_composioSearchResults.isNotEmpty) ...[
        const SizedBox(height: 8),
        ..._composioSearchResults.map((item) {
          final toolkit = item['slug'] as String;
          final name = item['name'] as String? ?? toolkit;
          final description = item['description'] as String? ?? '';
          final count = item['tools_count'];
          final busy = _composioBusyToolkit == toolkit;
          final managed = item['managed_auth'] is List &&
              (item['managed_auth'] as List).isNotEmpty;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(name),
            subtitle: Text([
              if (description.isNotEmpty) description,
              if (count is num) '$count herramientas',
              managed ? 'OAuth administrado disponible' : 'Puede requerir configuración de autenticación',
            ].join(' · ')),
            trailing: FilledButton.tonal(
              onPressed: _composioBusyToolkit == null
                  ? () => _connectComposio(toolkit) : null,
              child: busy
                  ? const SizedBox.square(dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Conectar'),
            ),
          );
        }),
      ] else if (!_composioSearching && _composioSearch.text.trim().isNotEmpty) ...[
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('No hay resultados para esa búsqueda.',
              style: TextStyle(color: Colors.white60)),
        ),
      ],
    ],
  );

  Future<void> _connectComposio(String toolkit) async {
    if (_composioBusyToolkit != null) return;
    setState(() { _composioBusyToolkit = toolkit; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/$toolkit/connect',
          method: 'POST', body: const {});
      final redirectText = result['redirect_url'];
      if (redirectText is! String) throw StateError('El servidor no devolvió el enlace seguro de autorización.');
      final redirect = Uri.tryParse(redirectText);
      if (redirect == null || redirect.scheme != 'https' ||
          !const {'app.composio.dev', 'connect.composio.dev'}.contains(redirect.host) ||
          redirect.userInfo.isNotEmpty) {
        throw StateError('El enlace de autorización no pasó la validación de seguridad.');
      }
      final opened = await launchUrl(redirect, mode: LaunchMode.externalApplication);
      if (!opened) throw StateError('No se pudo abrir el navegador para autorizar la cuenta.');
      if (mounted) _notice('Autoriza la cuenta en Composio. Después vuelve a Sara y pulsa “Actualizar herramientas”.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _composioBusyToolkit = null);
    }
  }

  Future<void> _refreshComposioTools(String toolkit) async {
    if (_composioBusyToolkit != null) return;
    setState(() { _composioBusyToolkit = toolkit; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/$toolkit/tools');
      final items = result['items'];
      if (items is! List) throw StateError('El servidor devolvió un catálogo de herramientas inválido.');
      final count = items.whereType<Map<String, dynamic>>().length;
      if (mounted) {
        setState(() => _composioToolCounts[toolkit] = count);
        final name = _composioCatalog.firstWhere((item) => item['slug'] == toolkit)['name'];
        _notice('Se encontraron $count herramientas disponibles para $name.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _composioBusyToolkit = null);
    }
  }

  Future<void> _registerCustomMcp() async {
    if (!_customMcpForm.currentState!.validate() || _savingCustomMcp) return;
    setState(() { _savingCustomMcp = true; _error = null; });
    try {
      final result = await _request('/v1/integrations/composio/custom-mcp', method: 'POST', body: {
        'name': _customMcpName.text.trim(),
        'mcp_url': _customMcpUrl.text.trim(),
        'auth_mode': _customMcpAuthMode,
        if (_customMcpAuthMode == 'API_KEY') ...{
          'header_name': _customMcpHeader.text.trim(),
          'header_prefix': _customMcpHeaderPrefix == 'Ninguno' ? '' : _customMcpHeaderPrefix,
        },
        if (_customMcpAuthMode == 'DCR_OAUTH') 'discovery_url': _customMcpDiscoveryUrl.text.trim(),
      });
      final slug = result['toolkit'];
      final redirectText = result['redirect_url'];
      if (redirectText is String) {
        final redirect = Uri.tryParse(redirectText);
        if (redirect == null || redirect.scheme != 'https' ||
            !const {'app.composio.dev', 'connect.composio.dev'}.contains(redirect.host) ||
            redirect.userInfo.isNotEmpty) {
          throw StateError('El enlace de autorización del servidor MCP no pasó la validación de seguridad.');
        }
        final opened = widget.externalUrlLauncher != null
            ? await widget.externalUrlLauncher!(redirect)
            : await launchUrl(redirect, mode: LaunchMode.externalApplication);
        if (!opened) throw StateError('No se pudo abrir el flujo de autenticación de Composio.');
        if (mounted) _notice('Servidor $slug registrado para tu cuenta. Autoriza el acceso en Composio; aún no lo marcaré conectado hasta verificarlo.');
      } else if (result['tools_status'] == 'available' && result['tools_count'] is num) {
        if (mounted) _notice('Servidor $slug registrado y comprobado: Composio encontró ${result['tools_count']} herramientas.');
      } else {
        if (mounted) _notice('Servidor $slug registrado en Composio, pero todavía no pude verificar la lista de herramientas.');
      }
      if (mounted) setState(() {
        _customMcpName.clear();
        _customMcpUrl.clear();
        _customMcpDiscoveryUrl.clear();
      });
    } catch (error) {
      final message = error.toString().replaceFirst('Bad state: ', '');
      if (mounted) setState(() => _error = message.contains('composio_permission_or_plan_required')
          ? 'Composio requiere un plan compatible con servidores MCP privados por usuario. No cambié el plan ni hice ningún pago.'
          : message);
    } finally {
      if (mounted) setState(() => _savingCustomMcp = false);
    }
  }

  Widget _customMcpRegistrationPanel() => ExpansionTile(
    key: const ValueKey('custom-mcp-panel'),
    initiallyExpanded: true,
    leading: const Icon(Icons.add_link),
    title: const Text('Añadir servidor MCP personalizado'),
    subtitle: const Text('Sin elegir un proveedor fijo · Composio'),
    childrenPadding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
    children: [
      const Align(alignment: Alignment.centerLeft, child: Text(
        'Necesitas la URL HTTPS pública del MCP. No pongas claves ni tokens dentro de la URL. Si requiere autenticación, Composio abre su flujo seguro; no escribas secretos en el chat.',
        style: TextStyle(color: Colors.white70, height: 1.4),
      )),
      const SizedBox(height: 10),
      Form(key: _customMcpForm, child: Column(children: [
        TextFormField(
          key: const ValueKey('custom-mcp-name'), controller: _customMcpName,
          decoration: _field('Nombre del servidor', hint: 'Mis herramientas'),
          validator: (value) => value == null || value.trim().length < 4 || value.trim().length > 30
              ? 'Usa un nombre de 4 a 30 caracteres.' : null,
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: const ValueKey('custom-mcp-url'), controller: _customMcpUrl,
          decoration: _field('URL del servidor MCP', hint: 'https://mcp.ejemplo.com/mcp'),
          keyboardType: TextInputType.url, validator: _https,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('custom-mcp-auth-mode'), value: _customMcpAuthMode,
          decoration: _field('Método de autenticación'),
          items: const [
            DropdownMenuItem(value: 'NO_AUTH', child: Text('Sin autenticación')),
            DropdownMenuItem(value: 'API_KEY', child: Text('API Key (Composio la solicitará)')),
            DropdownMenuItem(value: 'DCR_OAUTH', child: Text('OAuth con registro dinámico (DCR)')),
          ],
          onChanged: (value) { if (value != null) setState(() => _customMcpAuthMode = value); },
        ),
        if (_customMcpAuthMode == 'API_KEY') ...[
          const SizedBox(height: 8),
          TextFormField(
            key: const ValueKey('custom-mcp-header'), controller: _customMcpHeader,
            decoration: _field('Encabezado de API Key', hint: 'Authorization o X-API-Key'),
            validator: (value) => value == null || value.trim().isEmpty ? 'Indica el encabezado que espera tu servidor.' : null,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey('custom-mcp-header-prefix'), value: _customMcpHeaderPrefix,
            decoration: _field('Prefijo del encabezado'),
            items: const ['Bearer', 'Token', 'ApiKey', 'Ninguno'].map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
            onChanged: (value) { if (value != null) setState(() => _customMcpHeaderPrefix = value); },
          ),
        ],
        if (_customMcpAuthMode == 'DCR_OAUTH') ...[
          const SizedBox(height: 8),
          TextFormField(
            key: const ValueKey('custom-mcp-discovery-url'), controller: _customMcpDiscoveryUrl,
            decoration: _field('URL de descubrimiento OAuth', hint: 'https://ejemplo.com/.well-known/oauth-authorization-server'),
            keyboardType: TextInputType.url, validator: _https,
          ),
        ],
        const SizedBox(height: 8),
        const Text('La autenticación privada por usuario puede requerir un plan Composio Pro. No se cambia ningún plan ni se cobra nada desde esta pantalla.',
            style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.4)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          key: const ValueKey('custom-mcp-register'),
          onPressed: _savingCustomMcp ? null : _registerCustomMcp,
          icon: _savingCustomMcp ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link),
          label: const Text('Registrar servidor MCP'),
        )),
      ])),
    ],
  );

  Widget _composioIntegrationsPanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.hub_outlined),
          const SizedBox(width: 8),
          const Expanded(child: Text('Motor compartido de integraciones',
              style: TextStyle(fontWeight: FontWeight.w700))),
          const Chip(label: Text('Composio')),
        ]),
        const SizedBox(height: 6),
        const Text(
          'Conecta tus cuentas una sola vez. Sara utiliza el mismo motor para descubrir y consultar las herramientas autorizadas; cada plataforma requiere tu autorización.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        const SizedBox(height: 10),
        ..._composioCatalog.map((provider) {
          final toolkit = provider['slug']!;
          final count = _composioToolCounts[toolkit];
          final busy = _composioBusyToolkit == toolkit;
          final icon = switch (provider['icon']) {
            'mail' => Icons.mail_outline,
            'code' => Icons.code,
            'forum' => Icons.forum_outlined,
            'music' => Icons.music_note_outlined,
            'description' => Icons.description_outlined,
            'calendar' => Icons.calendar_month_outlined,
            _ => Icons.extension_outlined,
          };
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon),
            title: Text(provider['name']!),
            subtitle: Text(count == null
                ? provider['detail']!
                : provider['detail']! + ' · $count herramientas detectadas'),
            trailing: Wrap(spacing: 4, children: [
              IconButton(
                tooltip: 'Actualizar herramientas',
                onPressed: _composioBusyToolkit == null
                    ? () => _refreshComposioTools(toolkit) : null,
                icon: const Icon(Icons.refresh),
              ),
              FilledButton.tonal(
                onPressed: _composioBusyToolkit == null
                    ? () => _connectComposio(toolkit) : null,
                child: busy
                    ? const SizedBox.square(dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Conectar'),
              ),
            ]),
          );
        }),
        const Divider(),
        _customMcpRegistrationPanel(),
        const Divider(),
        _composioCatalogSearchPanel(),
        const SizedBox(height: 8),
        const Text(
          'Los servidores MCP personalizados se registran privados para tu usuario. Composio sincroniza sus herramientas; antes de usar cualquier acción que modifique datos, Sara debe pedir aprobación.',
          style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.4),
        ),
      ]),
    ),
  );

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Este campo es obligatorio.' : null;

  String? _https(String? value) {
    final uri = value == null ? null : Uri.tryParse(value.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return 'Introduce una dirección HTTPS válida.';
    }
    return null;
  }

  Future<void> _saveSite() async {
    if (!_websiteForm.currentState!.validate() || _savingSite) return;
    setState(() { _savingSite = true; _error = null; });
    try {
      await _request('/v1/credentials', method: 'POST', body: {
        'label': _siteLabel.text.trim(),
        'website_url': _siteUrl.text.trim(),
        'username': _siteUser.text.trim(),
        'password': _sitePassword.text,
      });
      _siteLabel.clear();
      _siteUrl.clear();
      _siteUser.clear();
      _sitePassword.clear();
      await _refresh();
      if (mounted) _notice('Credenciales web guardadas cifradas.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _savingSite = false);
    }
  }

  bool _isApiHostApproved(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return false;
    return _approvedProviders.values.any((approved) {
      final approvedUri = Uri.tryParse(approved);
      return approvedUri != null && approvedUri.host.toLowerCase() == uri.host.toLowerCase();
    });
  }

  Future<void> _saveApi() async {
    if (!_apiForm.currentState!.validate() || _savingApi) return;
    if (!_isApiHostApproved(_apiUrl.text)) {
      _notice('Este dominio no está autorizado todavía. No se envió ni guardó la clave API. Solicita al administrador que lo incluya en la lista permitida.');
      return;
    }
    setState(() { _savingApi = true; _error = null; });
    try {
      final result = await _request('/v1/integrations/api', method: 'POST', body: {
        'name': _apiName.text.trim(),
        'base_url': _apiUrl.text.trim(),
        'auth_type': _authType,
        'secret': _authType == 'none' ? '' : _apiSecret.text,
      });
      _apiSecret.clear();
      await _refresh();
      if (result['authorization_required'] == true) {
        if (mounted) _notice('Dominio pendiente de autorización del administrador. La clave API no se guardó.');
      } else {
        _apiName.clear();
        _apiUrl.clear();
        if (mounted) _notice('API guardada. La credencial se cifra en el servidor.');
      }
    } catch (error) {
      final message = error.toString().replaceFirst('Bad state: ', '');
      if (mounted) {
        setState(() => _error = message.contains('api_connector_host_not_allowlisted')
            ? 'Este dominio aún no está aprobado. No se guardó ninguna clave. Vuelve a pulsar Guardar para enviar la solicitud al administrador.'
            : message);
      }
    } finally {
      if (mounted) setState(() => _savingApi = false);
    }
  }


  Future<void> _submitProviderRequest() async {
    final name = _requestProviderName.text.trim();
    final purpose = _requestPurpose.text.trim();
    if (name.isEmpty || name.length > 80 || purpose.isEmpty || purpose.length > 500) {
      _notice('Escribe el nombre del servicio y qué necesitas hacer con él.');
      return;
    }
    await _sendConnectionRequest(name, purpose);
    if (mounted) {
      _requestProviderName.clear();
      _requestPurpose.clear();
    }
  }

  Future<void> _sendConnectionRequest(String service, String purpose) async {
    if (_sendingProviderRequest) return;
    setState(() { _sendingProviderRequest = true; _error = null; });
    try {
      await _request('/v1/integrations/discovery-requests', method: 'POST', body: {
        'provider_name': service,
        'purpose': purpose,
      });
      await _refresh();
      if (mounted) _notice('Solicitud enviada. Sara y el administrador revisarán cómo conectar $service.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sendingProviderRequest = false);
    }
  }

  Future<void> _askSaraToConnect() async {
    final service = _connectionService.text.trim();
    final goal = _connectionGoal.text.trim();
    if (service.isEmpty || service.length > 100 || goal.isEmpty || goal.length > 500) {
      _notice('Escribe el nombre de la herramienta y qué quieres hacer con ella.');
      return;
    }
    if (_askingSaraToConnect) return;
    setState(() { _askingSaraToConnect = true; _error = null; });
    try {
      final result = await _request('/v1/chat', method: 'POST', body: {
        'prompt': [
          'Quiero conectar $service con Sara para este objetivo: $goal.',
          'Actúa como una guía de integraciones para una persona sin conocimientos técnicos.',
          'Investiga primero la documentación oficial actual del servicio y usa búsqueda web si está disponible.',
          'Explica en español sencillo, con pasos numerados y acciones concretas en la pantalla que la persona debe abrir y el botón que debe pulsar.',
          'Comprueba si existe un conector oficial disponible en Sara antes de proponer una integración nueva.',
          'Si no existe, explica la opción realista más sencilla entre OAuth oficial, MCP o API oficial; distingue claramente lo que Sara ya puede hacer de lo que todavía requiere desarrollo o aprobación del administrador.',
          'No inventes conectores, URLs, endpoints, permisos ni capacidades. Incluye enlaces oficiales cuando existan.',
          'No afirmes que la herramienta quedó conectada: esta solicitud solo pide orientación y no autoriza cambios ni acciones externas.',
          'Nunca solicites contraseñas, códigos de verificación, tokens ni claves secretas en el chat. Si se necesita un secreto, explica que debe introducirse únicamente en un formulario seguro de la aplicación.',
          'Evita pedir al usuario que conozca una URL base, JSON, código o configuración técnica. Si falta un dato, haz una sola pregunta sencilla.',
          'Termina indicando qué paso puede realizar ahora y qué parte requiere aprobación o implementación.',
        ].join('\\n'),
        'web_search': true,
      });
      final answer = result['answer'];
      if (answer is! String || answer.trim().isEmpty) {
        throw StateError('Sara no devolvió una guía para esta herramienta.');
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Guía para conectar $service'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(child: SelectableText(answer)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cerrar'),
            ),
            FilledButton.icon(
              onPressed: _sendingProviderRequest ? null : () async {
                Navigator.of(dialogContext).pop();
                await _sendConnectionRequest(service, goal);
              },
              icon: const Icon(Icons.add_link),
              label: const Text('Solicitar esta integración'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _askingSaraToConnect = false);
    }
  }

  Widget _connectionGuidePanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('Conecta cualquier herramienta con Sara',
              style: TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        const Text(
          'Dinos qué servicio quieres conectar y para qué. Sara intentará localizar la documentación oficial y te explicará cómo hacerlo paso a paso, sin pedirte que conozcas APIs ni direcciones técnicas.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('connection-service'),
          controller: _connectionService,
          textInputAction: TextInputAction.next,
          decoration: _field('¿Qué herramienta quieres conectar?', hint: 'Ej. Spotify, Trello o Dropbox'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('connection-goal'),
          controller: _connectionGoal,
          minLines: 2,
          maxLines: 3,
          decoration: _field('¿Qué quieres que Sara haga con ella?',
              hint: 'Ej. consultar mis listas y organizar mis tareas'),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _askingSaraToConnect ? null : _askSaraToConnect,
            icon: _askingSaraToConnect
                ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.integration_instructions),
            label: Text(_askingSaraToConnect ? 'Preparando guía…' : 'Pedir a Sara una guía paso a paso'),
          ),
        ),
      ]),
    ),
  );

  Widget _providerRequestsPanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Solicitudes de integración', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Solicitar un proveedor nuevo', style: TextStyle(fontWeight: FontWeight.w700)),
        const Text('Solo necesitas el nombre del servicio y lo que quieres hacer. Sara investigará la documentación; no necesitas conocer una URL ni introducir claves.',
            style: TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('provider-request-name'),
          controller: _requestProviderName,
          decoration: _field('¿Qué herramienta quieres conectar?', hint: 'Ej. Spotify o Trello'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('provider-request-purpose'),
          controller: _requestPurpose,
          decoration: _field('¿Qué quieres que Sara haga con ella?'),
          maxLines: 3,
          maxLength: 500,
        ),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: _sendingProviderRequest ? null : _submitProviderRequest,
          icon: _sendingProviderRequest
            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.outgoing_mail),
          label: const Text('Solicitar nueva integración'),
        )),
        const Divider(height: 24),
        const Text('Mis solicitudes', style: TextStyle(fontWeight: FontWeight.w700)),
        if (_providerRequests.isEmpty)
          const Text('Todavía no has enviado solicitudes.', style: TextStyle(color: Colors.white60))
        else
          ..._providerRequests.map((request) {
            final status = request['status'] as String? ?? 'pending';
            final label = status == 'in_review' ? 'En revisión técnica' : status == 'rejected' ? 'Rechazada' : 'Pendiente';
            final icon = status == 'approved' ? Icons.verified : status == 'rejected' ? Icons.cancel_outlined : Icons.hourglass_top;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Text(request['provider_name'] as String? ?? 'Proveedor'),
              subtitle: Text('$label${request['review_note'] is String ? ' · ${request['review_note']}' : ''}'),
            );
          }),
      ]),
    ),
  );

  Future<void> _delete(String path, String label) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar credencial'),
        content: Text('¿Eliminar $label? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _request(path, method: 'DELETE');
      await _refresh();
      if (mounted) _notice('Credencial eliminada.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }


  Widget _approvedApiProvidersPanel() {
    final entries = _approvedProviders.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lista permanente de APIs aprobadas',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const Text('Estos dominios están autorizados por el administrador y se conservan en el servidor.',
                style: TextStyle(color: Colors.white60, fontSize: 12)),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Todavía no hay proveedores aprobados.',
                    style: TextStyle(color: Colors.white60)),
              )
            else
              ...entries.map((entry) => ListTile(
                key: ValueKey('approved-api-${entry.key}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.verified, color: Colors.greenAccent),
                title: Text(entry.key),
                subtitle: Text(entry.value),
                trailing: const Text('Aprobada'),
              )),
          ],
        ),
      ),
    );
  }

  void _notice(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  InputDecoration _field(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  Widget _heading(String title, IconData icon) => Row(children: [
    Icon(icon, color: Theme.of(context).colorScheme.primary),
    const SizedBox(width: 8),
    Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
  ]);

  Widget _savedList(
    String title,
    String empty,
    List<Map<String, dynamic>> rows,
    String nameKey,
    String detailKey,
    String routePrefix,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (_loading && rows.isEmpty) const LinearProgressIndicator()
        else if (rows.isEmpty) Text(empty, style: const TextStyle(color: Colors.white60))
        else ...rows.map((item) {
          final id = item['id'] as String? ?? '';
          final name = item[nameKey] as String? ?? 'Sin nombre';
          final detail = item[detailKey] as String? ?? '';
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.verified_user_outlined),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
              tooltip: 'Eliminar',
              icon: const Icon(Icons.delete_outline),
              onPressed: id.isEmpty ? null : () => _delete('$routePrefix/$id', name),
            ),
          );
        }),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('API web y credenciales'),
      actions: [
        IconButton(tooltip: 'Actualizar', onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh)),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
          'Conecta páginas web y servicios API a Sara. Las claves se cifran en el servidor y no se muestran al volver a abrir esta pantalla.',
          style: TextStyle(height: 1.45),
        ),
        _composioIntegrationsPanel(),
        const SizedBox(height: 16),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
            child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
          ),
        ],
        const SizedBox(height: 16),
        _connectionGuidePanel(),
        const SizedBox(height: 20),
        _heading('Credenciales de página web', Icons.language),
        const SizedBox(height: 10),
        Form(
          key: _websiteForm,
          child: Column(children: [
            TextFormField(controller: _siteLabel, decoration: _field('Nombre del sitio'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: _siteUrl, decoration: _field('Página web', hint: 'https://ejemplo.com'), keyboardType: TextInputType.url, validator: _https),
            const SizedBox(height: 10),
            TextFormField(controller: _siteUser, decoration: _field('Usuario o correo'), validator: _required, autofillHints: const [AutofillHints.username]),
            const SizedBox(height: 10),
            TextFormField(controller: _sitePassword, decoration: _field('Contraseña'), obscureText: true, validator: _required, autofillHints: const [AutofillHints.password]),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _savingSite ? null : _saveSite,
              icon: _savingSite ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.lock_outline),
              label: const Text('Guardar credenciales web'),
            )),
          ]),
        ),
        const SizedBox(height: 10),
        _savedList('Páginas guardadas', 'Todavía no hay credenciales web.', _sites, 'label', 'origin', '/v1/credentials'),
        const SizedBox(height: 24),
        _heading('Credenciales de API', Icons.api),
        const SizedBox(height: 10),
        Form(
          key: _apiForm,
          child: Column(children: [
            DropdownButtonFormField<String>(
              value: _selectedProvider,
              decoration: _field('Proveedor API (opcional)'),
              isExpanded: true,
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('API personalizada')),
                ...{..._providerCatalog.keys, ..._approvedProviders.keys}.map((provider) => DropdownMenuItem<String>(
                  value: provider,
                  child: Text(provider),
                )),
              ],
              onChanged: (provider) {
                setState(() {
                  _selectedProvider = provider;
                  if (provider != null) {
                    _apiName.text = provider;
                    _apiUrl.text = _providerCatalog[provider] ?? _approvedProviders[provider] ?? ''; 
                  }
                });
              },
            ),
            const SizedBox(height: 10),
            TextFormField(key: const ValueKey('api-name'), controller: _apiName, decoration: _field('Nombre de la API'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(
              key: const ValueKey('api-base-url'),
              controller: _apiUrl,
              decoration: _field('Dirección base', hint: 'https://api.ejemplo.com'),
              keyboardType: TextInputType.url,
              validator: _https,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _authType,
              decoration: _field('Autenticación'),
              items: const [
                DropdownMenuItem(value: 'bearer', child: Text('Bearer token')),
                DropdownMenuItem(value: 'api_key', child: Text('API Key')),
                DropdownMenuItem(value: 'none', child: Text('Sin autenticación')),
              ],
              onChanged: (value) { if (value != null) setState(() => _authType = value); },
            ),
            if (_authType != 'none') ...[
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('api-secret'),
                controller: _apiSecret,
                decoration: _field(_authType == 'api_key' ? 'API Key' : 'Bearer token'),
                obscureText: true,
                validator: (value) => _isApiHostApproved(_apiUrl.text) ? _required(value) : null,
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _savingApi ? null : _saveApi,
              icon: _savingApi ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.key),
              label: Text(_isApiHostApproved(_apiUrl.text)
                ? 'Guardar credenciales API'
                : 'Dominio no autorizado'),
            )),
          ]),
        ),
        const SizedBox(height: 10),
        _savedList('APIs guardadas', 'Todavía no hay conectores API.', _apis, 'name', 'base_url', '/v1/integrations/api'),
        const SizedBox(height: 12),
        _approvedApiProvidersPanel(),
        const SizedBox(height: 18),
        _providerRequestsPanel(),
        const SizedBox(height: 18),
        const Text(
          'Las claves API se cifran en el servidor y solo se aceptan dominios autorizados por el administrador. Las operaciones que modifican datos requieren aprobación individual. Guardar una credencial web no significa que Sara ya pueda iniciar sesión automáticamente.',
          style: TextStyle(fontSize: 12, height: 1.45, color: Colors.white70),
        ),
      ]),
    ),
  );
}
