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
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  static const String productionUrl =
      'https://ai-agent-ultimate.gonzalez24029.workers.dev';

  @override
  State<SaraWebCredentialsScreen> createState() => _SaraWebCredentialsScreenState();
}

class _SaraWebCredentialsScreenState extends State<SaraWebCredentialsScreen> {
  // Known public API roots. Empty values intentionally require a provider-specific URL.
  static const Map<String, String> _providerCatalog = {
    'cloudflare': 'https://api.cloudflare.com/client/v4',
    'supabase': '',
    'gitlab': 'https://gitlab.com/api/v4',
    'github': 'https://api.github.com',
    'openai': 'https://api.openai.com/v1',
    'anthropic': 'https://api.anthropic.com/v1',
    'google_generative_language': 'https://generativelanguage.googleapis.com/v1beta',
    'groq': 'https://api.groq.com/openai/v1',
    'felo_ai': '',
    'firebase': 'https://firestore.googleapis.com/v1',
    'google': 'https://www.googleapis.com',
    'microsoft_graph': 'https://graph.microsoft.com/v1.0',
    'slack': 'https://slack.com/api',
    'discord': 'https://discord.com/api/v10',
    'telegram': 'https://api.telegram.org',
    'notion': 'https://api.notion.com/v1',
    'trello': 'https://api.trello.com/1',
    'stripe': 'https://api.stripe.com/v1',
    'paypal': 'https://api-m.paypal.com',
    'shopify': '',
    'aws': '',
    'vercel': 'https://api.vercel.com',
    'netlify': 'https://api.netlify.com/api/v1',
    'sentry': 'https://sentry.io/api/0',
    'resend': 'https://api.resend.com',
    'twilio': 'https://api.twilio.com/2010-04-01',
    'cloudinary': '',
    'google_maps': 'https://maps.googleapis.com/maps/api',
    'zapier': '',
    'linear': 'https://api.linear.app',
    'jira': '',
    'airtable': 'https://api.airtable.com/v0',
    'asana': 'https://app.asana.com/api/1.0',
    'dropbox': 'https://api.dropboxapi.com/2',
    'zoom': 'https://api.zoom.us/v2',
  };

  String? _selectedProvider;

  late final Uri _baseUri = widget.baseUri ?? Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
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
  final _apiHeader = TextEditingController(text: 'x-api-key');
  final _apiPurpose = TextEditingController();

  String _authType = 'bearer';
  bool _loading = false;
  bool _savingSite = false;
  bool _savingApi = false;
  List<Map<String, dynamic>> _hostRequests = [];
  String? _error;
  List<Map<String, dynamic>> _sites = [];
  List<Map<String, dynamic>> _apis = [];
  Map<String, String> _approvedProviders = {};
  List<Map<String, dynamic>> _integrationCatalog = [];
  final Map<String, Map<String, dynamic>> _oauthConnections = {};
  final Set<String> _connectingProviders = {};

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
    _apiHeader.dispose();
    _apiPurpose.dispose();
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
        !const {'ai-agent-ultimate.gonzalez24029.workers.dev', 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'}.contains(_baseUri.host) ||
        _baseUri.userInfo.isNotEmpty) {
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
        _request('/v1/integrations/api-requests'),
        _request('/v1/integrations/api-providers'),
        _request('/v1/integrations/github'),
        _request('/v1/integrations/gitlab'),
        _request('/v1/integrations/slack'),
        _request('/v1/integrations/google'),
        _request('/v1/integrations/microsoft'),
        _request('/v1/integrations/notion'),
        _request('/v1/integrations/discord'),
      ]);
      final siteRows = results[0]['credentials'];
      final apiRows = results[1]['integrations'];
      final hostRows = results[2]['requests'];
      final providerRows = results[3]['providers'];
      final catalogRows = results[3]['catalog'];
      if (siteRows is! List || apiRows is! List || hostRows is! List || providerRows is! List || (catalogRows != null && catalogRows is! List)) {
        throw StateError('El servidor devolvió listas inválidas.');
      }
      if (!mounted) return;
      setState(() {
        _sites = siteRows.whereType<Map<String, dynamic>>().toList();
        _apis = apiRows.whereType<Map<String, dynamic>>().toList();
        _hostRequests = hostRows.whereType<Map<String, dynamic>>().toList();
        _integrationCatalog = (catalogRows is List ? catalogRows : const <dynamic>[]).whereType<Map<String, dynamic>>().toList();
        _oauthConnections['github'] = results[4];
        _oauthConnections['gitlab'] = results[5];
        _oauthConnections['slack'] = results[6];
        _oauthConnections['google'] = results[7];
        _oauthConnections['microsoft'] = results[8];
        _oauthConnections['notion'] = results[9];
        _oauthConnections['discord'] = results[10];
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

  Future<void> _connectOAuthProvider(String provider) async {
    if (_connectingProviders.contains(provider)) return;
    setState(() { _connectingProviders.add(provider); _error = null; });
    try {
      final result = await _request('/v1/integrations/$provider/connect', method: 'POST');
      final rawUrl = result['authorization_url'];
      final uri = rawUrl is String ? Uri.tryParse(rawUrl) : null;
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw StateError('El servidor no devolvió un enlace OAuth válido.');
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('No se pudo abrir la autorización de $provider.');
      }
      if (mounted) _notice('Autoriza $provider en la página oficial y vuelve aquí. Después actualiza el estado.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _connectingProviders.remove(provider));
    }
  }

  Future<void> _disconnectOAuthProvider(String provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Desconectar proveedor'),
        content: Text('¿Quieres revocar la conexión guardada de $provider en Sara?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Desconectar')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _request('/v1/integrations/$provider', method: 'DELETE');
      await _refresh();
      if (mounted) _notice('$provider desconectado de Sara.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Widget _oauthConnectionsPanel() {
    Widget row(String provider, String title) {
      final connection = _oauthConnections[provider] ?? const <String, dynamic>{};
      final connected = connection['connected'] == true;
      final account = connection['account'] ?? connection['workspace'];
      final busy = _connectingProviders.contains(provider);
      return ListTile(
        key: ValueKey('oauth-provider-$provider'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(connected ? Icons.link : Icons.link_off, color: connected ? Colors.greenAccent : Colors.white60),
        title: Text(title),
        subtitle: Text(connected ? 'Conectado${account is String && account.isNotEmpty ? ' · $account' : ''}' : 'Sin conectar'),
        trailing: connected
          ? TextButton(onPressed: () => _disconnectOAuthProvider(provider), child: const Text('Desconectar'))
          : OutlinedButton(
              onPressed: busy ? null : () => _connectOAuthProvider(provider),
              child: busy ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Conectar'),
            ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Conexiones oficiales OAuth', style: TextStyle(fontWeight: FontWeight.w700)),
          const Text('La autorización se abre en el proveedor oficial. Sara guarda los tokens cifrados y asociados a tu cuenta.', style: TextStyle(color: Colors.white60, fontSize: 12)),
          row('github', 'GitHub'),
          const Divider(height: 1),
          row('gitlab', 'GitLab'),
          const Divider(height: 1),
          row('slack', 'Slack'),
          const Divider(height: 1),
          row('google', 'Google Workspace · Drive, Gmail y Calendar'),
          const Divider(height: 1),
          row('microsoft', 'Microsoft 365 · OneDrive, Outlook y Calendar'),
          const Divider(height: 1),
          row('notion', 'Notion'),
          const Divider(height: 1),
          row('discord', 'Discord · Servidores'),
        ]),
      ),
    );
  }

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
      await _submitApiProviderRequest();
      return;
    }
    setState(() { _savingApi = true; _error = null; });
    try {
      final result = await _request('/v1/integrations/api', method: 'POST', body: {
        'name': _apiName.text.trim(),
        if (_selectedProvider != null) 'provider_id': _selectedProvider,
        'base_url': _apiUrl.text.trim(),
        'auth_type': _authType,
        if (_authType == 'api_key') 'auth_header': _apiHeader.text.trim(),
        'secret': _authType == 'none' ? '' : _apiSecret.text,
      });
      _apiSecret.clear();
      await _refresh();
      if (result['authorization_required'] == true) {
        if (mounted) _notice('Dominio pendiente de autorización del administrador. La clave API no se guardó.');
      } else {
        _apiName.clear();
        _apiUrl.clear();
        _apiPurpose.clear();
        _apiHeader.text = 'x-api-key';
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


  Future<void> _submitApiProviderRequest() async {
    if (_savingApi) return;
    if (_required(_apiName.text) != null || _https(_apiUrl.text) != null) {
      _notice('Completa el nombre y una dirección HTTPS válida.');
      return;
    }
    if (_apiPurpose.text.trim().isEmpty) {
      _notice('Explica para qué necesitas conectar este proveedor.');
      return;
    }
    setState(() { _savingApi = true; _error = null; });
    try {
      // Only metadata is submitted while a provider is pending. The API secret
      // stays in the form and is cleared; it is never sent or stored pre-approval.
      final result = await _request('/v1/integrations/api-requests', method: 'POST', body: {
        'provider_name': _apiName.text.trim(),
        'base_url': _apiUrl.text.trim(),
        'purpose': _apiPurpose.text.trim(),
      });
      _apiSecret.clear();
      await _refresh();
      if (mounted) {
        _notice(result['duplicate'] == true
            ? 'Ya existe una solicitud pendiente para este dominio.'
            : 'Solicitud enviada automáticamente al panel admin. No se compartió ninguna clave API.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _savingApi = false);
    }
  }

  Future<void> _requestApiProvider() => _submitApiProviderRequest();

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

  Widget _integrationCatalogPanel() {
    String statusLabel(String status) => switch (status) {
      'configured_in_staging' => 'Configurado en Staging',
      'partial' => 'Parcial',
      'planned' => 'Planificado',
      _ => 'Reconocido; falta conectar',
    };
    Color statusColor(String status) => switch (status) {
      'configured_in_staging' => Colors.greenAccent,
      'partial' => Colors.amberAccent,
      'planned' => Colors.blueGrey,
      _ => Colors.white60,
    };
    final rows = [..._integrationCatalog]
      ..sort((a, b) => (a['name'] as String? ?? '').compareTo(b['name'] as String? ?? ''));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Catálogo de integraciones de Sara', style: TextStyle(fontWeight: FontWeight.w700)),
          const Text('El estado indica el avance del código, no que tu cuenta externa esté conectada.', style: TextStyle(color: Colors.white60, fontSize: 12)),
          if (rows.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('Catálogo no disponible en esta versión del servidor.', style: TextStyle(color: Colors.white60)))
          else ...rows.map((item) {
            final status = item['status'] as String? ?? 'recognized_only';
            final capabilities = (item['capabilities'] as List?)?.whereType<String>().toList() ?? const <String>[];
            return ListTile(
              key: ValueKey('provider-catalog-${item['id']}'),
              contentPadding: EdgeInsets.zero,
              title: Text(item['name'] as String? ?? item['id'] as String? ?? 'Proveedor'),
              subtitle: Text('${statusLabel(status)}${capabilities.isEmpty ? '' : ' · ${capabilities.join(', ')}'}'),
              trailing: Icon(Icons.circle, size: 10, color: statusColor(status)),
            );
          }),
        ]),
      ),
    );
  }

  Widget _apiProviderRequestsPanel() => Card(
    child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Solicitudes de proveedores API', style: TextStyle(fontWeight: FontWeight.w700)),
      if (_hostRequests.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Todavía no has solicitado proveedores API.', style: TextStyle(color: Colors.white60)))
      else ..._hostRequests.map((item) {
        final status = item['status'] as String? ?? 'pending';
        final label = status == 'pending' ? 'Pendiente de revisión' : status == 'approved' ? 'Aprobada' : 'Rechazada';
        return ListTile(contentPadding: EdgeInsets.zero, leading: Icon(status == 'approved' ? Icons.verified_outlined : status == 'rejected' ? Icons.cancel_outlined : Icons.hourglass_top),
          title: Text('${item['provider_name'] ?? 'Proveedor'} · ${item['host'] ?? ''}'),
          subtitle: Text(label + (item['review_note'] is String ? '\nNota: ${item['review_note']}' : '')));
      }),
    ])),
  );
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
        if (_error != null) ...[
          const SizedBox(height: 12),
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
            child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
          ),
        ],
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
                ..._integrationCatalog.map((provider) => DropdownMenuItem<String>(
                  value: provider['id'] as String,
                  child: Text(provider['name'] as String),
                )),
              ],
              onChanged: (providerId) {
                setState(() {
                  _selectedProvider = providerId;
                  if (providerId != null) {
                    final provider = _integrationCatalog.firstWhere((item) => item['id'] == providerId);
                    final providerName = provider['name'] as String;
                    _apiName.text = providerName;
                    _apiUrl.text = _providerCatalog[providerId] ?? _approvedProviders[providerName] ?? '';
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
            if (_authType == 'api_key') ...[
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('api-key-header'),
                controller: _apiHeader,
                decoration: _field('Nombre del encabezado HTTP', hint: 'x-api-key, api-key, X-Auth-Token'),
                validator: (value) {
                  final header = value?.trim() ?? '';
                  if (!RegExp(r"^[A-Za-z0-9!#$%&'*+.^_`|~-]{1,80}$").hasMatch(header) ||
                      RegExp(r"^(authorization|host|content-length|connection|transfer-encoding|cookie|set-cookie|proxy-|sec-|cf-)", caseSensitive: false).hasMatch(header)) {
                    return 'Escribe un encabezado HTTP válido y permitido.';
                  }
                  return null;
                },
              ),
            ],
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
                : 'Enviar API a aprobación'),
            )),
          ]),
        ),
        const SizedBox(height: 10),
        const SizedBox(height: 10),
        TextFormField(
          key: const ValueKey('api-purpose'),
          controller: _apiPurpose,
          decoration: _field('Motivo para solicitar este proveedor', hint: 'Ej.: conectar GitLab para consultar mis repositorios'),
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _savingApi ? null : _requestApiProvider, icon: const Icon(Icons.approval_outlined), label: const Text('Solicitar aprobación del proveedor'))),
        const SizedBox(height: 10),
        _savedList('APIs guardadas', 'Todavía no hay conectores API.', _apis, 'name', 'base_url', '/v1/integrations/api'),
        const SizedBox(height: 12),
        _oauthConnectionsPanel(),
        const SizedBox(height: 12),
        _integrationCatalogPanel(),
        const SizedBox(height: 12),
        _approvedApiProvidersPanel(),
        const SizedBox(height: 12),
        _apiProviderRequestsPanel(),
        const SizedBox(height: 18),
        const Text(
          'Catálogo inicial de proveedores conocidos y modo API personalizada. Los dominios nuevos quedan pendientes hasta que un administrador los autorice aquí. La clave API no se guarda mientras la solicitud esté pendiente. Las operaciones que modifican datos requieren aprobación individual. Guardar una credencial web no significa que Sara ya pueda iniciar sesión automáticamente.',
          style: TextStyle(fontSize: 12, height: 1.45, color: Colors.white70),
        ),
      ]),
    ),
  );
}
