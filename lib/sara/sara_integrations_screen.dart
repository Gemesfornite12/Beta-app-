import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'github_integration_card.dart';

/// Owner-scoped API connectors and encrypted credential management for Sara.
class SaraIntegrationsScreen extends StatefulWidget {
  const SaraIntegrationsScreen({super.key});

  @override
  State<SaraIntegrationsScreen> createState() => SaraIntegrationsScreenState();
}

class SaraIntegrationsScreenState extends State<SaraIntegrationsScreen> {
  static final Uri _baseUri = Uri.parse(
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );
  final _client = http.Client();
  final _name = TextEditingController();
  final _baseUrl = TextEditingController();
  final _apiKeyHeader = TextEditingController(text: 'x-api-key');
  final _path = TextEditingController(text: '/posts/1');
  final _query = TextEditingController(text: 'query { __typename }');
  final _credentialLabel = TextEditingController();
  final _credentialOrigin = TextEditingController();
  final _credentialSecret = TextEditingController();
  final _serviceLabel = TextEditingController();
  final _serviceWebsite = TextEditingController();
  final _serviceUsername = TextEditingController();
  final _servicePassword = TextEditingController();
  final _oauthClientId = TextEditingController();
  final _oauthClientSecret = TextEditingController();
  final _oauthScopes = TextEditingController();
  final _oauthAuthUrl = TextEditingController();
  final _oauthTokenUrl = TextEditingController();
  String _oauthProvider = 'google';
  List<Map<String, dynamic>> _connectors = [];
  List<Map<String, dynamic>> _credentials = [];
  List<Map<String, dynamic>> _providers = [];
  String _providerFilter = '';
  String _protocol = 'rest';
  String _authMode = 'none';
  String _credentialType = 'api_key';
  String? _selectedProviderId;
  Set<String> _allowedAuthModes = {'none', 'api_key', 'bearer', 'oauth2'};
  String? _error;
  String? _result;
  bool _loading = true;
  bool _working = false;

  /// Prefills the provider catalog from a request made in Sara chat.
  void prepareProvider(String provider) {
    final requested = provider.trim();
    final query = requested.toLowerCase()
        .replaceFirst(RegExp(r'^(quiero +)?(conectar|añadir|agregar) +'), '')
        .trim();
    _providerFilter = query;
    _name.text = requested;
    if (_providers.isNotEmpty) {
      _recognizeProvider(query);
    } else if (mounted) {
      setState(() => _error = 'Proveedor solicitado desde Sara. Se reconocerá al cargar el catálogo; si no aparece, podrás configurarlo como API personalizada.');
    }
  }

  void _recognizeProvider(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return;
    for (final provider in _providers) {
      final name = (provider['name'] as String? ?? '').toLowerCase();
      final id = (provider['id'] as String? ?? '').toLowerCase();
      if (normalized == name || normalized == id) {
        _selectProvider(provider);
        return;
      }
    }
    if (mounted) {
      setState(() {
        _selectedProviderId = null;
        _allowedAuthModes = {'none', 'api_key', 'bearer', 'oauth2'};
        _name.text = query;
        _error = 'Proveedor no catalogado. Sara lo tratará como API personalizada: selecciona REST o GraphQL y el método de autenticación indicado por su documentación.';
      });
    }
  }

  void _selectProvider(Map<String, dynamic> provider) {
    final protocols = provider['protocols'] is List
        ? (provider['protocols'] as List).whereType<String>().toSet()
        : <String>{};
    final methods = provider['auth_methods'] is List
        ? (provider['auth_methods'] as List).whereType<String>().toSet()
        : <String>{};
    final defaultProtocol = provider['default_protocol'] as String? ?? 'rest';
    final defaultAuth = provider['default_auth_mode'] as String? ?? 'none';
    if (!{'rest', 'graphql'}.contains(defaultProtocol) ||
        !protocols.contains(defaultProtocol) || methods.isEmpty ||
        !methods.contains(defaultAuth)) {
      setState(() => _error = provider['note'] as String? ??
          'Este proveedor todavía no tiene un adaptador ejecutable.');
      return;
    }
    setState(() {
      _selectedProviderId = provider['id'] as String?;
      _name.text = provider['name'] as String? ?? '';
      _baseUrl.text = provider['default_base_url'] as String? ?? '';
      _apiKeyHeader.text = provider['api_key_header'] as String? ?? 'x-api-key';
      _protocol = defaultProtocol;
      _authMode = defaultAuth;
      _allowedAuthModes = methods;
      _credentialType = defaultAuth == 'bearer' ? 'token' : 'api_key';
      if (_protocol == 'graphql') _path.text = '/graphql';
      if (_protocol == 'rest') _path.text = '/posts/1';
      _oauthProvider = _selectedProviderId == 'google'
          ? 'google'
          : _selectedProviderId == 'microsoft' ? 'microsoft' : 'custom';
      _error = provider['note'] as String? ??
          'Proveedor reconocido: $_protocol · autenticación $_authMode.';
    });
  }

  void _detectProviderByName(String value) {
    final query = value.trim().toLowerCase();
    if (query.isEmpty) return;
    for (final provider in _providers) {
      final name = (provider['name'] as String? ?? '').toLowerCase();
      final id = (provider['id'] as String? ?? '').toLowerCase();
      if (query == name || query == id) {
        _selectProvider(provider);
        return;
      }
    }
    if (_selectedProviderId != null) {
      setState(() {
        _selectedProviderId = null;
        _allowedAuthModes = {'none', 'api_key', 'bearer', 'oauth2'};
      });
    }
  }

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
    _apiKeyHeader.dispose();
    _path.dispose();
    _query.dispose();
    _credentialLabel.dispose();
    _credentialOrigin.dispose();
    _credentialSecret.dispose();
    _serviceLabel.dispose();
    _serviceWebsite.dispose();
    _serviceUsername.dispose();
    _servicePassword.dispose();
    _oauthClientId.dispose();
    _oauthClientSecret.dispose();
    _oauthScopes.dispose();
    _oauthAuthUrl.dispose();
    _oauthTokenUrl.dispose();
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
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final uri = _baseUri.resolve(path);
    final encoded = body == null ? null : jsonEncode(body);
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: encoded)
        : method == 'PATCH'
            ? await _client.patch(uri, headers: headers, body: encoded)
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
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _request('/v1/integrations'),
        _request('/v1/credentials'),
        _request('/v1/integrations/catalog'),
      ]);
      final rawConnectors = results[0]['connectors'];
      final rawCredentials = results[1]['credentials'];
      final rawProviders = results[2]['platforms'];
      final connectors = rawConnectors is List
          ? rawConnectors.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final credentials = rawCredentials is List
          ? rawCredentials.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final providers = rawProviders is List
          ? rawProviders.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (mounted) {
        setState(() {
          _connectors = connectors;
          _credentials = credentials;
          _providers = providers;
          _loading = false;
        });
      }
      if (mounted && _providerFilter.isNotEmpty) _recognizeProvider(_providerFilter);
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _addConnector() async {
    if (_name.text.trim().isEmpty || _baseUrl.text.trim().isEmpty) {
      setState(() => _error = 'Completa el nombre y la URL HTTPS.');
      return;
    }
    if (!_allowedAuthModes.contains(_authMode)) {
      setState(() => _error = 'El método de autenticación no es compatible con el proveedor seleccionado.');
      return;
    }
    if (!{'rest', 'graphql'}.contains(_protocol)) {
      setState(() => _error = 'Solo se pueden registrar conectores REST y GraphQL en esta versión.');
      return;
    }
    setState(() { _working = true; _error = null; _result = null; });
    try {
      await _request('/v1/integrations', method: 'POST', body: {
        'name': _name.text.trim(),
        'baseUrl': _baseUrl.text.trim(),
        'protocol': _protocol,
        'authMode': _authMode,
        if (_authMode == 'api_key') 'apiKeyHeader': _apiKeyHeader.text.trim(),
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

  Future<void> _startOAuth(Map<String, dynamic> connector) async {
    final id = connector['id'];
    if (id is! String) return;
    setState(() { _working = true; _error = null; _result = null; });
    try {
      await _request('/v1/integrations/$id/oauth2/config', method: 'POST', body: {
        'provider': _oauthProvider,
        'client_id': _oauthClientId.text.trim(),
        if (_oauthClientSecret.text.isNotEmpty) 'client_secret': _oauthClientSecret.text,
        if (_oauthScopes.text.trim().isNotEmpty) 'scopes': _oauthScopes.text.trim(),
        if (_oauthProvider == 'custom') ...{
          'authorization_url': _oauthAuthUrl.text.trim(),
          'token_url': _oauthTokenUrl.text.trim(),
        },
      });
      final started = await _request('/v1/integrations/$id/oauth2/connect', method: 'POST');
      final authUrl = started['authorization_url'];
      if (authUrl is! String || !authUrl.startsWith('https://')) {
        throw StateError('El proveedor no devolvió una URL HTTPS de autorización.');
      }
      final opened = await launchUrl(Uri.parse(authUrl), mode: LaunchMode.externalApplication);
      if (!opened) throw StateError('No se pudo abrir el navegador seguro.');
      if (mounted) setState(() => _result = 'Se abrió la autorización oficial del proveedor. Completa el acceso allí y vuelve a Sara.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _configureOAuthFor(Map<String, dynamic> connector) async {
    final id = connector['id'];
    if (id is! String) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Autorizar ${connector['name'] ?? 'proveedor'}'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Usa las credenciales OAuth de una aplicación registrada en el proveedor. Nunca compartas tu contraseña personal con Sara.'),
          DropdownButtonFormField<String>(
            value: _oauthProvider,
            decoration: const InputDecoration(labelText: 'Tipo de proveedor'),
            items: const [
              DropdownMenuItem(value: 'google', child: Text('Google')),
              DropdownMenuItem(value: 'microsoft', child: Text('Microsoft')),
              DropdownMenuItem(value: 'custom', child: Text('OAuth 2.0 personalizado')),
            ],
            onChanged: (v) => setState(() => _oauthProvider = v ?? 'google'),
          ),
          TextField(controller: _oauthClientId, decoration: const InputDecoration(labelText: 'OAuth Client ID')),
          TextField(controller: _oauthClientSecret, obscureText: true, decoration: const InputDecoration(labelText: 'Client Secret (si aplica)')),
          TextField(controller: _oauthScopes, decoration: const InputDecoration(labelText: 'Permisos / scopes')),
          if (_oauthProvider == 'custom') ...[
            TextField(controller: _oauthAuthUrl, decoration: const InputDecoration(labelText: 'Authorization URL HTTPS')),
            TextField(controller: _oauthTokenUrl, decoration: const InputDecoration(labelText: 'Token URL HTTPS')),
          ],
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continuar')),
        ],
      ),
    );
    if (confirmed == true) await _startOAuth(connector);
  }

  Future<void> _saveCredential() async {
    final label = _credentialLabel.text.trim();
    final origin = _credentialOrigin.text.trim();
    final secret = _credentialSecret.text;
    if (label.isEmpty || origin.isEmpty || secret.isEmpty) {
      setState(() => _error = 'Completa nombre, URL HTTPS y secreto.');
      return;
    }
    setState(() { _working = true; _error = null; });
    try {
      await _request('/v1/credentials', method: 'POST', body: {
        'label': label,
        'website_url': origin,
        'credential_type': _credentialType,
        'secret': secret,
      });
      _credentialSecret.clear();
      _credentialLabel.clear();
      await _load();
      if (mounted) setState(() => _result = 'Credencial guardada cifrada y asociada a tu cuenta.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _saveServiceCredential() async {
    final label = _serviceLabel.text.trim();
    final website = _serviceWebsite.text.trim();
    final username = _serviceUsername.text.trim();
    final password = _servicePassword.text;
    final parsed = Uri.tryParse(website);
    if (label.isEmpty || username.isEmpty || password.isEmpty ||
        parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty) {
      setState(() => _error = 'Completa el nombre, la URL HTTPS, el correo/usuario y la contraseña.');
      return;
    }
    setState(() { _working = true; _error = null; _result = null; });
    try {
      await _request('/v1/credentials', method: 'POST', body: {
        'label': label,
        'website_url': website,
        'credential_type': 'login',
        'username': username,
        'password': password,
      });
      _servicePassword.clear();
      _serviceUsername.clear();
      _serviceLabel.clear();
      await _load();
      if (mounted) {
        setState(() => _result =
            'Acceso guardado cifrado y asociado a tu cuenta. El inicio de sesión en el sitio requiere un conector compatible con ese servicio.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _bindCredential(Map<String, dynamic> connector) async {
    final id = connector['id'];
    if (id is! String) return;
    final origin = Uri.tryParse(connector['base_url'] as String? ?? '')?.origin;
    final compatible = _credentials.where((credential) {
      final type = credential['credential_type'];
      return credential['origin'] == origin &&
          ((_authModeFor(connector) == 'bearer' && type == 'token') ||
           (_authModeFor(connector) == 'api_key' && type == 'api_key'));
    }).toList();
    if (compatible.isEmpty) {
      setState(() => _error =
          'No hay credenciales compatibles para este dominio. Guarda primero un token o API Key con la misma URL HTTPS.');
      return;
    }
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Asociar credencial'),
        content: DropdownButtonFormField<String>(
          value: compatible.first['id'] as String,
          items: compatible.map((credential) => DropdownMenuItem(
            value: credential['id'] as String,
            child: Text(credential['label'] as String? ?? 'Credencial'),
          )).toList(),
          onChanged: (value) => Navigator.pop(context, value),
          decoration: const InputDecoration(labelText: 'Credencial de tu cuenta'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        ],
      ),
    );
    if (selected == null) return;
    setState(() { _working = true; _error = null; });
    try {
      await _request('/v1/integrations/$id/credential',
          method: 'POST', body: {'credential_id': selected});
      await _load();
      if (mounted) setState(() => _result = 'Credencial asociada al conector. El secreto no se mostró en pantalla.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String _authModeFor(Map<String, dynamic> connector) =>
      connector['auth_mode'] as String? ?? 'none';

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
      final response = await _request('/v1/integrations/$id/execute',
          method: 'POST',
          body: {
            'method': isGraphql ? 'POST' : 'GET',
            'path': path,
            if (isGraphql) 'body': {'query': _query.text.trim()},
          });
      if (mounted) {
        setState(() {
          _result = const JsonEncoder.withIndent('  ').convert(response);
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _deleteConnector(Map<String, dynamic> connector) async {
    final id = connector['id'];
    if (id is! String) return;
    final yes = await _confirm('Eliminar conector',
        '¿Eliminar ${connector['name'] as String? ?? 'esta API'}?');
    if (yes != true) return;
    await _run(() async {
      await _request('/v1/integrations/$id', method: 'DELETE');
      await _load();
    });
  }

  Future<void> _deleteCredential(Map<String, dynamic> credential) async {
    final id = credential['id'];
    if (id is! String) return;
    final yes = await _confirm('Eliminar credencial',
        'Se eliminará el secreto cifrado ${credential['label'] ?? ''}. Los conectores que lo usan dejarán de autenticar.');
    if (yes != true) return;
    await _run(() async {
      await _request('/v1/credentials/$id', method: 'DELETE');
      await _load();
    });
  }

  Future<bool?> _confirm(String title, String message) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmar')),
      ],
    ),
  );

  Future<void> _run(Future<void> Function() action) async {
    setState(() { _working = true; _error = null; });
    try { await action(); }
    catch (error) { if (mounted) setState(() => _error = error.toString()); }
    finally { if (mounted) setState(() => _working = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Conectores de Sara AI', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Conecta servicios y administra credenciales privadas asociadas a tu cuenta. Los secretos se cifran en el servidor y nunca se devuelven al dispositivo al consultar la lista.'),
          const SizedBox(height: 16),
          const GitHubIntegrationCard(),
          const SizedBox(height: 20),
          Text('Catálogo de proveedores', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text('Puedes pedir cualquier proveedor por nombre. Si no aparece en el catálogo, usa API REST o GraphQL personalizada con su documentación oficial.'),
          const SizedBox(height: 10),
          TextField(
            decoration: const InputDecoration(labelText: 'Buscar proveedor', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
            onChanged: (value) => setState(() => _providerFilter = value.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
          ..._providers.where((provider) {
            final q = _providerFilter;
            return q.isEmpty || (provider['name'] as String? ?? '').toLowerCase().contains(q) ||
                (provider['id'] as String? ?? '').toLowerCase().contains(q) ||
                (provider['category'] as String? ?? '').toLowerCase().contains(q);
          }).map((provider) => Card(
            child: ListTile(
              leading: const Icon(Icons.hub_outlined),
              title: Text(provider['name'] as String? ?? 'Proveedor'),
              subtitle: Text(
                '${provider['default_protocol'] ?? 'custom'} · ${provider['default_auth_mode'] ?? 'not supported'} · ${provider['status'] ?? 'custom_connector'}',
              ),
              trailing: const Icon(Icons.add_circle_outline),
              onTap: () => _selectProvider(provider),
            ),
          )),
          const SizedBox(height: 20),
          Text('Agregar conector API', style: Theme.of(context).textTheme.titleMedium),
          if (_selectedProviderId != null)
            Text('Perfil reconocido: $_selectedProviderId · $_protocol · $_authMode', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 12),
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
          DropdownButtonFormField<String>(
            value: _authMode,
            decoration: const InputDecoration(labelText: 'Autenticación', border: OutlineInputBorder()),
            items: [
              if (_allowedAuthModes.contains('none'))
                const DropdownMenuItem(value: 'none', child: Text('Pública / sin credenciales')),
              if (_allowedAuthModes.contains('api_key'))
                const DropdownMenuItem(value: 'api_key', child: Text('API Key · cabecera x-api-key')),
              if (_allowedAuthModes.contains('bearer'))
                const DropdownMenuItem(value: 'bearer', child: Text('Bearer token · Authorization')),
              if (_allowedAuthModes.contains('oauth2'))
                const DropdownMenuItem(value: 'oauth2', child: Text('OAuth 2.0 · autorización oficial')),
            ],
            onChanged: _working ? null : (value) => setState(() {
              _authMode = value ?? 'none';
              if (_authMode == 'bearer') _credentialType = 'token';
              if (_authMode == 'api_key') _credentialType = 'api_key';
            }),
          ),
          const SizedBox(height: 12),
          TextField(controller: _name, onChanged: _detectProviderByName, decoration: const InputDecoration(labelText: 'Nombre del proveedor', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: _baseUrl, keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'URL base HTTPS', hintText: 'https://api.example.com', border: OutlineInputBorder())),
          if (_authMode == 'api_key') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _apiKeyHeader,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Nombre de cabecera para API Key',
                hintText: 'x-api-key',
                helperText: 'Ejemplos: x-api-key, apikey',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _working ? null : _addConnector,
            icon: const Icon(Icons.add_link),
            label: const Text('Agregar conector de solo lectura'),
          ),
          const Divider(height: 32),
          Text('Sara · Conector de servicios', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text('Guarda el acceso de un servicio web en tu bóveda privada. El formulario se completa dentro de Sara en Android y iOS. Solo se podrá iniciar sesión automáticamente cuando exista un conector compatible y el proveedor permita ese método.'),
          const SizedBox(height: 12),
          TextField(
            controller: _serviceLabel,
            decoration: const InputDecoration(
              labelText: 'Nombre del servicio',
              hintText: 'Proton Mail',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _serviceWebsite,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Página web HTTPS',
              hintText: 'https://mail.proton.me',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _serviceUsername,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Correo electrónico o usuario',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _servicePassword,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Contraseña o contraseña de aplicación',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _working ? null : _saveServiceCredential,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Guardar servicio de forma cifrada'),
          ),
          const SizedBox(height: 8),
          const Text(
            'No todos los sitios aceptan contraseñas mediante integraciones. Si el proveedor exige OAuth, contraseña de aplicación o autenticación multifactor, Sara deberá usar ese flujo oficial.',
            style: TextStyle(fontSize: 12),
          ),
          const Divider(height: 32),
          Text('Credenciales API de mi cuenta', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text('Cada secreto queda asociado al usuario autenticado. Usa el dominio exacto del proveedor para poder vincularlo a un conector.'),
          const SizedBox(height: 12),
          TextField(controller: _credentialLabel,
            decoration: const InputDecoration(labelText: 'Nombre (ej. GitHub personal)', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: _credentialOrigin, keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'URL HTTPS del proveedor', hintText: 'https://api.github.com', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _credentialType,
            decoration: const InputDecoration(labelText: 'Tipo de credencial', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'api_key', child: Text('API Key')),
              DropdownMenuItem(value: 'token', child: Text('Bearer token')),
            ],
            onChanged: _working ? null : (value) => setState(() => _credentialType = value ?? 'api_key'),
          ),
          const SizedBox(height: 12),
          TextField(controller: _credentialSecret, obscureText: true,
            autocorrect: false, enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Secreto (se oculta al escribir)', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _working ? null : _saveCredential,
            icon: const Icon(Icons.lock),
            label: const Text('Guardar credencial cifrada'),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text('Mis credenciales', style: Theme.of(context).textTheme.titleMedium)),
            Text('${_credentials.length}/100', style: Theme.of(context).textTheme.labelMedium),
          ]),
          if (!_loading && _credentials.isEmpty)
            const Text('Todavía no hay credenciales guardadas.'),
          ..._credentials.map((credential) => Card(
            child: ListTile(
              leading: const Icon(Icons.key),
              title: Text(credential['label'] as String? ?? 'Credencial'),
              subtitle: Text('${credential['credential_type'] ?? 'secret'} · ${credential['origin'] ?? ''}'),
              trailing: IconButton(
                tooltip: 'Eliminar credencial',
                onPressed: _working ? null : () => _deleteCredential(credential),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          )),
          const Divider(height: 32),
          Text('Conectores asociados a Sara', style: Theme.of(context).textTheme.titleMedium),
          if (_loading) const Center(child: Padding(
            padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
          if (!_loading && _connectors.isEmpty)
            const Text('Todavía no tienes APIs conectadas.'),
          ..._connectors.map((connector) => Card(
            child: ListTile(
              leading: const Icon(Icons.api),
              title: Text(connector['name'] as String? ?? 'API'),
              subtitle: Text(
                '${connector['protocol'] ?? 'rest'} · ${connector['status'] ?? 'unknown'} · ${connector['auth_mode'] ?? 'none'}'
                '${connector['credential_configured'] == true ? ' · credencial asociada' : ''}\n'
                '${connector['base_url'] ?? ''}',
              ),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'bind') _bindCredential(connector);
                  if (value == 'oauth') _configureOAuthFor(connector);
                  if (value == 'test') _test(connector);
                  if (value == 'delete') _deleteConnector(connector);
                },
                itemBuilder: (context) => [
                  if (connector['auth_mode'] == 'api_key' || connector['auth_mode'] == 'bearer')
                    const PopupMenuItem(value: 'bind', child: Text('Asociar credencial')),
                  if (connector['auth_mode'] == 'oauth2')
                    const PopupMenuItem(value: 'oauth', child: Text('Configurar / iniciar sesión OAuth')),
                  const PopupMenuItem(value: 'test', child: Text('Probar lectura')),
                  const PopupMenuItem(value: 'delete', child: Text('Eliminar conector')),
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
            Text('Resultado', style: Theme.of(context).textTheme.titleMedium),
            SelectableText(_result!, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ],
      ),
    ),
  );
}
