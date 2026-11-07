import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// User-friendly page/API connection flow. Protocol details stay on the server.
class SaraUniversalConnectorsScreen extends StatefulWidget {
  const SaraUniversalConnectorsScreen({super.key, this.inlineMode = false, this.initialProvider});
  final bool inlineMode;
  final String? initialProvider;
  @override
  State<SaraUniversalConnectorsScreen> createState() => _SaraUniversalConnectorsScreenState();
}

class _SaraUniversalConnectorsScreenState extends State<SaraUniversalConnectorsScreen> {
  static final Uri _base = Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
  final http.Client _client = http.Client();
  final _name = TextEditingController(), _url = TextEditingController();
  final _secret = TextEditingController(), _username = TextEditingController();
  String _access = 'none';
  bool _busy = false, _loading = true, _secureExpanded = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialProvider != null) _name.text = widget.initialProvider!;
    _load();
  }
  @override
  void dispose() {
    _client.close(); _name.dispose(); _url.dispose(); _secret.dispose(); _username.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión en Sara para conectar tus servicios.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    final headers = <String, String>{'accept':'application/json','authorization':'Bearer $token',if(body != null)'content-type':'application/json'};
    final uri = _base.resolve(path);
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: jsonEncode(body))
        : method == 'DELETE' ? await _client.delete(uri, headers: headers) : await _client.get(uri, headers: headers);
    dynamic data;
    try { data = jsonDecode(response.body); } catch (_) { throw StateError('Respuesta inesperada del servidor (${response.statusCode}).'); }
    if (data is! Map<String, dynamic>) throw StateError('Respuesta no válida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = (data['error'] ?? '').toString();
      if (code == 'api_connector_host_not_allowlisted') throw StateError('Este servicio aún no está habilitado para conectarse. El equipo de Sara debe autorizar su dominio.');
      if (code == 'unauthorized') throw StateError('Tu sesión venció. Vuelve a iniciar sesión.');
      if (code == 'api_connector_vault_not_configured' || code == 'api_connector_encryption_key_invalid') {
        throw StateError('El almacenamiento seguro no está disponible en este entorno.');
      }
      if (code == 'api_connector_limit_reached') throw StateError('Llegaste al máximo de servicios que puedes guardar.');
      throw StateError('No se pudo completar la solicitud (${response.statusCode}).');
    }
    return data;
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/integrations/api');
      final rows = data['connectors'];
      final parsed = rows is List ? rows.whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList() : <Map<String,dynamic>>[];
      if (mounted) setState(() => _items = parsed);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Bad state: ', ''));
    } finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _showAddDialog() async {
    _name.clear(); _url.clear(); _secret.clear(); _username.clear();
    _access = 'none'; _secureExpanded = false;
    final save = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: const Text('Conectar un servicio'),
        content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Conecta una página web, aplicación o servicio a Sara.\nIntroduce la dirección del servicio que deseas conectar.'),
            const SizedBox(height: 16),
            TextField(
              controller: _url, keyboardType: TextInputType.url, autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Dirección del servicio',
                hintText: 'Ejemplo: https://api.ejemplo.com',
                prefixIcon: Icon(Icons.link),
              ),
            ),
            const SizedBox(height: 10),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre (opcional)', hintText: 'Ej. Mi servicio')),
            const SizedBox(height: 8),
            const Text('Sara detectará la información de conexión cuando sea posible. Si el servicio requiere autorización, podrás configurarla de forma segura.', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: _secureExpanded,
              onExpansionChanged: (v) => refresh(() => _secureExpanded = v),
              leading: const Icon(Icons.shield_outlined),
              title: const Text('Configurar acceso seguro'),
              subtitle: const Text('Opcional si el servicio requiere autorización'),
              children: [
                Align(alignment: Alignment.centerLeft, child: Text('¿Qué datos te pidió el proveedor?', style: Theme.of(context).textTheme.titleSmall)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _access,
                  decoration: const InputDecoration(labelText: 'Acceso'),
                  items: const [
                    DropdownMenuItem(value:'none',child:Text('No requiere acceso')),
                    DropdownMenuItem(value:'bearer',child:Text('Token privado')),
                    DropdownMenuItem(value:'api_key',child:Text('Clave de acceso')),
                    DropdownMenuItem(value:'basic',child:Text('Usuario y contraseña')),
                  ],
                  onChanged: (v) => refresh(() => _access = v ?? 'none'),
                ),
                if (_access == 'bearer' || _access == 'api_key') ...[
                  const SizedBox(height: 10),
                  TextField(controller: _secret, obscureText: true, autocorrect: false, enableSuggestions: false,
                    decoration: InputDecoration(labelText: _access == 'bearer' ? 'Token privado' : 'Clave de acceso', prefixIcon: const Icon(Icons.lock_outline))),
                ],
                if (_access == 'basic') ...[
                  const SizedBox(height: 10),
                  TextField(controller: _username, autocorrect: false, decoration: const InputDecoration(labelText: 'Usuario')),
                  const SizedBox(height: 8),
                  TextField(controller: _secret, obscureText: true, decoration: const InputDecoration(labelText: 'Contraseña')),
                ],
                const SizedBox(height: 8),
                const Text('Las credenciales se envían al servidor mediante tu sesión y se guardan cifradas. Nunca compartas aquí contraseñas de tu cuenta principal si el proveedor no las requiere para su API.', style: TextStyle(fontSize: 12)),
              ],
            ),
          ],
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: _busy ? null : () => Navigator.pop(dialogContext, true), child: const Text('Continuar')),
        ],
      ),
    ));
    if (save == true) await _create();
  }

  Future<void> _create() async {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      setState(() => _error = 'Introduce una dirección HTTPS válida del servicio.'); return;
    }
    if ((_access == 'bearer' || _access == 'api_key') && _secret.text.trim().isEmpty) {
      setState(() => _error = 'Falta el dato de acceso que te proporcionó el servicio.'); return;
    }
    if (_access == 'basic' && (_username.text.trim().isEmpty || _secret.text.isEmpty)) {
      setState(() => _error = 'Completa el usuario y la contraseña.'); return;
    }
    final auth = <String,dynamic>{'type':'none'};
    if (_access == 'bearer') auth.addAll({'type':'bearer','token':_secret.text});
    if (_access == 'api_key') auth.addAll({'type':'api_key','header_name':'x-api-key','token':_secret.text});
    if (_access == 'basic') auth.addAll({'type':'basic','username':_username.text.trim(),'password':_secret.text});
    setState(() { _busy = true; _error = null; });
    try {
      final discovery = await _request('/v1/integrations/api/discover', method: 'POST', body: {'url': uri.toString()});
      if (discovery['detected'] != true) {
        throw StateError((discovery['message'] ?? 'No se pudo identificar una conexión compatible.').toString());
      }
      if (discovery['access_may_be_required'] == true && _access == 'none') {
        throw StateError('Sara detectó que el servicio podría requerir autorización. Abre “Configurar acceso seguro” e indica los datos que te proporcionó el proveedor.');
      }
      final detectedUrl = discovery['base_url'];
      if (detectedUrl is! String) throw StateError('No se recibió una dirección válida del servicio.');
      final label = _name.text.trim().isEmpty ? (discovery['label']?.toString() ?? uri.host) : _name.text.trim();
      await _request('/v1/integrations/api', method: 'POST', body: {
        'label': label, 'protocol': 'rest', 'base_url': detectedUrl, 'auth': auth,
        'allowed_methods': ['GET'], 'allow_write': false,
      });
      _secret.clear();
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Servicio guardado. La conexión aún debe verificarse con el proveedor.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Bad state: ', ''));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _delete(Map<String,dynamic> item) async {
    final id = item['id']; if (id is! String) return;
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Quitar servicio'),
      content: Text('¿Quieres quitar “${item['label'] ?? 'este servicio'}” de tu cuenta?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Quitar')),
      ],
    ));
    if (yes != true) return;
    setState(() => _busy = true);
    try { await _request('/v1/integrations/api/$id', method: 'DELETE'); await _load(); }
    catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Bad state: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Widget _buildInlineForm() => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Row(children: [const Icon(Icons.add_link), const SizedBox(width: 8), Expanded(child: Text('Conectar ${widget.initialProvider ?? 'un servicio'}', style: Theme.of(context).textTheme.titleMedium)), const Icon(Icons.shield_outlined)]),
    const SizedBox(height: 8),
    const Text('Completa los datos de la API. Usa una credencial específica para API, no la contraseña de tu cuenta personal.'),
    const SizedBox(height: 12),
    TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre de la plataforma', prefixIcon: Icon(Icons.apps))),
    const SizedBox(height: 8),
    TextField(controller: _url, keyboardType: TextInputType.url, autocorrect: false, decoration: const InputDecoration(labelText: 'URL base de la API', hintText: 'https://api.ejemplo.com', prefixIcon: Icon(Icons.link))),
    const SizedBox(height: 8),
    DropdownButtonFormField<String>(value: _access, decoration: const InputDecoration(labelText: 'Tipo de autenticación'), items: const [
      DropdownMenuItem(value: 'none', child: Text('Sin autenticación')),
      DropdownMenuItem(value: 'bearer', child: Text('Token Bearer')),
      DropdownMenuItem(value: 'api_key', child: Text('API key')),
      DropdownMenuItem(value: 'basic', child: Text('Usuario y contraseña de API')),
    ], onChanged: _busy ? null : (value) => setState(() => _access = value ?? 'none')),
    if (_access == 'bearer' || _access == 'api_key') ...[
      const SizedBox(height: 8),
      TextField(controller: _secret, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: _access == 'bearer' ? 'Token privado' : 'Clave API', prefixIcon: const Icon(Icons.lock_outline))),
    ],
    if (_access == 'basic') ...[
      const SizedBox(height: 8),
      TextField(controller: _username, autocorrect: false, decoration: const InputDecoration(labelText: 'Usuario')),
      const SizedBox(height: 8),
      TextField(controller: _secret, obscureText: true, decoration: const InputDecoration(labelText: 'Contraseña de API')),
    ],
    ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Avanzado y seguridad'), subtitle: const Text('Permisos y almacenamiento de credenciales'), children: const [
      ListTile(dense: true, leading: Icon(Icons.visibility_outlined), title: Text('Solo lectura'), subtitle: Text('Se permiten solicitudes GET. No se podrán crear, modificar ni borrar datos.')),
      ListTile(dense: true, leading: Icon(Icons.lock_outline), title: Text('Protección'), subtitle: Text('El servidor debe guardar las credenciales cifradas. No se incluyen en el historial.')),
    ]),
    if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    FilledButton.icon(onPressed: _busy ? null : _create, icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined), label: Text(_busy ? 'Guardando…' : 'Guardar conexión')),
    const SizedBox(height: 4),
    const Text('Para GitHub y servicios OAuth, utiliza la autorización oficial del proveedor; nunca introduzcas aquí la contraseña de GitHub.', style: TextStyle(fontSize: 11)),
  ])));

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    if (widget.inlineMode) ...[
      _buildInlineForm(),
      if (_items.isNotEmpty) ..._items.map((item) => Card(child: ListTile(leading: const Icon(Icons.cloud_done_outlined), title: Text(item['label']?.toString() ?? 'Servicio'), subtitle: const Text('Guardado · Solo lectura')))),
    ] else ...[
    Card(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.language)),
        title: const Text('Página web o API'),
        subtitle: const Text('Introduce la dirección del servicio que deseas conectar.'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _busy ? null : _showAddDialog,
      ),
    ),
    if (_error != null) ...[
      const SizedBox(height: 10),
      Material(color: Theme.of(context).colorScheme.errorContainer, borderRadius: BorderRadius.circular(12),
        child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)))),
    ],
    const SizedBox(height: 12),
    Row(children: [
      Expanded(child: Text('Servicios conectados', style: Theme.of(context).textTheme.titleMedium)),
      IconButton(onPressed: _loading || _busy ? null : _load, tooltip: 'Actualizar', icon: const Icon(Icons.refresh)),
    ]),
    if (_loading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
    else if (_items.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Aún no has conectado ningún servicio.'))
    else ..._items.map((item) => Card(child: ListTile(
      leading: const CircleAvatar(child: Icon(Icons.cloud_outlined)),
      title: Text(item['label']?.toString() ?? 'Servicio'),
      subtitle: Text('${item['base_url'] ?? ''}\nGuardado · Solo consultas permitidas'),
      isThreeLine: true,
      trailing: IconButton(tooltip: 'Quitar servicio', onPressed: _busy ? null : () => _delete(item), icon: const Icon(Icons.delete_outline)),
    ))),
    const SizedBox(height: 8),
    const Text('Guardar un servicio no garantiza que el proveedor permita la conexión. Sara todavía no utiliza estas conexiones automáticamente desde el chat.', style: TextStyle(fontSize: 12)),
    ],
  ]);
}
