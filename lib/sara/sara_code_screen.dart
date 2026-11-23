import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class SaraCodeScreen extends StatefulWidget {
  const SaraCodeScreen({super.key, required this.uid, required this.baseUri, this.client, this.tokenProvider});
  final String uid;
  final Uri baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  @override
  State<SaraCodeScreen> createState() => _SaraCodeScreenState();
}

class _SaraCodeScreenState extends State<SaraCodeScreen> with SingleTickerProviderStateMixin {
  late final http.Client _http = widget.client ?? http.Client();
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _prompt = TextEditingController(), _context = TextEditingController(), _code = TextEditingController();
  final Map<String, bool> _connected = {'github': false, 'gitlab': false};
  final List<Map<String, dynamic>> _repos = [];
  String _provider = 'github', _language = 'javascript';
  String? _model, _message, _error, _approvalId, _codeHash;
  Map<String, dynamic>? _execution;
  bool _loading = false, _loadingRepos = false, _generating = false, _preparing = false, _executing = false;

  @override
  void initState() { super.initState(); _refresh(); }
  @override
  void dispose() {
    _tabs.dispose(); _prompt.dispose(); _context.dispose(); _code.dispose();
    if (widget.client == null) _http.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final t = await widget.tokenProvider!();
      if (t.isEmpty) throw StateError('Sesión no válida.');
      return t;
    }
    final u = FirebaseAuth.instance.currentUser;
    if (u == null || u.uid != widget.uid) throw StateError('Inicia sesión para usar Sara Code.');
    final t = await u.getIdToken();
    if (t == null || t.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return t;
  }

  Future<Map<String, dynamic>> _api(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    const hosts = {'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev', 'ai-agent-ultimate.gonzalez24029.workers.dev'};
    if (widget.baseUri.scheme != 'https' || !hosts.contains(widget.baseUri.host)) throw StateError('Servidor no permitido.');
    final h = {'accept': 'application/json', 'authorization': 'Bearer ' + await _token(), if (body != null) 'content-type': 'application/json'};
    final uri = widget.baseUri.resolve(path);
    final r = method == 'POST'
      ? await _http.post(uri, headers: h, body: jsonEncode(body)).timeout(const Duration(seconds: 120))
      : method == 'DELETE'
        ? await _http.delete(uri, headers: h).timeout(const Duration(seconds: 30))
        : await _http.get(uri, headers: h).timeout(const Duration(seconds: 30));
    final d = jsonDecode(r.body);
    if (d is! Map<String, dynamic>) throw StateError('Respuesta inválida del servidor.');
    if (r.statusCode < 200 || r.statusCode >= 300) throw StateError((d['error'] ?? 'request_failed').toString() + ' (' + r.statusCode.toString() + ')');
    return d;
  }

  String _err(Object e) => e.toString().replaceFirst('Bad state: ', '');

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      for (final p in ['github', 'gitlab']) {
        final d = await _api('/v1/integrations/' + p);
        _connected[p] = d['connected'] == true;
      }
      if (mounted) setState(() {});
      if (_connected[_provider] == true) await _loadRepos();
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _connect(String p) async {
    try {
      final d = await _api('/v1/integrations/' + p + '/connect', method: 'POST', body: const {});
      final u = d['authorization_url'] is String ? Uri.tryParse(d['authorization_url']) : null;
      if (u == null || u.scheme != 'https' || !{'github.com', 'gitlab.com'}.contains(u.host)) throw StateError('Enlace OAuth no válido.');
      if (!await launchUrl(u, mode: LaunchMode.externalApplication)) throw StateError('No se pudo abrir OAuth.');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Autoriza el acceso y vuelve a Sara Code.')));
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
  }

  Future<void> _loadRepos() async {
    if (_connected[_provider] != true) return;
    setState(() { _loadingRepos = true; _repos.clear(); _error = null; });
    try {
      final d = await _api('/v1/integrations/' + _provider + '/repos?per_page=50');
      if (d['repositories'] is! List) throw StateError('Lista de repositorios inválida.');
      _repos.addAll((d['repositories'] as List).whereType<Map<String, dynamic>>());
      if (mounted) setState(() {});
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _loadingRepos = false); }
  }

  Future<void> _generate() async {
    if (_prompt.text.trim().isEmpty || _generating) return;
    setState(() { _generating = true; _error = null; _message = 'Generando propuesta con Qwen…'; _execution = null; });
    try {
      final d = await _api('/v1/code/generate', method: 'POST', body: {
        'prompt': _prompt.text.trim(), 'language': _language,
        if (_context.text.trim().isNotEmpty) 'context': _context.text.trim(),
      });
      if (d['output'] is! String || (d['output'] as String).trim().isEmpty) throw StateError('Sara no devolvió una propuesta.');
      _code.text = d['output']; _model = d['model'] as String?;
      _message = d['execution'] == 'not_executed' ? 'Propuesta generada. Todavía no se ha ejecutado.' : 'Propuesta recibida.';
      if (mounted) setState(() {});
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _generating = false); }
  }

  Future<void> _prepare() async {
    if (_code.text.trim().isEmpty || _preparing || _approvalId != null) return;
    setState(() { _preparing = true; _error = null; });
    try {
      final d = await _api('/v1/executor/code/prepare', method: 'POST', body: {'language': _language, 'code': _code.text});
      if (d['status'] != 'approval_required' || d['approval_id'] is! String || d['code_hash'] is! String) throw StateError('No se recibió aprobación válida.');
      _approvalId = d['approval_id']; _codeHash = d['code_hash'];
      if (mounted) setState(() {});
      final policy = d['policy'] is Map<String, dynamic> ? d['policy'] as Map<String, dynamic> : <String, dynamic>{};
      final yes = await showDialog<bool>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
        title: const Text('Aprobar ejecución'),
        content: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Lenguaje: ' + _language),
          Text('Vence: ' + (d['expires_at'] ?? 'en 5 minutos').toString()),
          Text('Red: ' + (policy['network_access'] == false ? 'desactivada' : 'no confirmada')),
          Text('Secretos: ' + (policy['secrets_access'] == false ? 'sin acceso' : 'no confirmado')),
          const SizedBox(height: 8), const Text('Código exacto:'),
          SelectableText(_code.text, maxLines: 8),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Rechazar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aprobar y ejecutar')),
        ],
      ));
      if (yes == true) { await _approve(); } else { await _reject(); }
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _preparing = false); }
  }

  Future<void> _reject() async {
    if (_approvalId == null || _codeHash == null) return;
    try {
      await _api('/v1/executor/code/reject', method: 'POST', body: {'approval_id': _approvalId, 'code_hash': _codeHash});
      if (mounted) setState(() { _approvalId = null; _codeHash = null; _message = 'Rechazado. El código no se ejecutó.'; });
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
  }

  Future<void> _approve() async {
    if (_approvalId == null || _codeHash == null || _executing) return;
    setState(() { _executing = true; _error = null; });
    try {
      final d = await _api('/v1/executor/code/approve', method: 'POST', body: {'approval_id': _approvalId, 'code_hash': _codeHash});
      if (mounted) setState(() { _execution = d; _approvalId = null; _codeHash = null; _message = 'Estado de ejecución: ' + (d['status'] ?? 'desconocido').toString(); });
    } catch (e) { if (mounted) setState(() { _error = _err(e); _approvalId = null; _codeHash = null; }); }
    finally { if (mounted) setState(() => _executing = false); }
  }

  String _repoName(Map<String, dynamic> r) => (r['full_name'] ?? r['path_with_namespace'] ?? r['name'] ?? 'Repositorio').toString();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sara Code'), actions: [IconButton(onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh))],
      bottom: TabBar(controller: _tabs, tabs: const [
        Tab(icon: Icon(Icons.hub_outlined), text: 'Conexiones'),
        Tab(icon: Icon(Icons.code), text: 'Código'),
        Tab(icon: Icon(Icons.folder_open), text: 'Repositorios'),
      ])),
    body: Column(children: [
      if (_error != null) Material(color: Theme.of(context).colorScheme.errorContainer, child: ListTile(leading: const Icon(Icons.error_outline), title: Text(_error!), trailing: IconButton(onPressed: () => setState(() => _error = null), icon: const Icon(Icons.close)))),
      Expanded(child: TabBarView(controller: _tabs, children: [_connections(), _codeTab(), _repoTab()])),
    ]),
  );

  Widget _connections() => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Conecta tus cuentas', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
    const Text('Cada usuario tiene sus propias conexiones. Los tokens OAuth se guardan cifrados en el servidor y no se muestran en la app.'),
    const SizedBox(height: 14),
    _providerCard('github', 'GitHub', Icons.code),
    _providerCard('gitlab', 'GitLab', Icons.merge_type),
    const Card(child: ListTile(leading: Icon(Icons.shield_outlined), title: Text('Seguridad por usuario'), subtitle: Text('Firebase identifica tu cuenta y el servidor cifra y aísla sus credenciales.'))),
    if (_loading) const LinearProgressIndicator(),
  ]);

  Widget _providerCard(String id, String label, IconData icon) => Card(child: ListTile(
    leading: CircleAvatar(child: Icon(icon)), title: Text(label), subtitle: Text(_connected[id] == true ? 'Conectado' : 'No conectado'),
    trailing: _connected[id] == true
      ? IconButton(tooltip: 'Desconectar', icon: const Icon(Icons.link_off), onPressed: () async {
          try { await _api('/v1/integrations/' + id, method: 'DELETE'); await _refresh(); }
          catch (e) { if (mounted) setState(() => _error = _err(e)); }
        })
      : FilledButton.tonal(onPressed: () => _connect(id), child: const Text('Conectar')),
  ));

  Widget _codeTab() => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Desarrolla con Sara', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
    const Text('Qwen prepara una propuesta. Nada se ejecuta automáticamente.'),
    const SizedBox(height: 12),
    DropdownButtonFormField<String>(value: _language, decoration: const InputDecoration(labelText: 'Lenguaje', border: OutlineInputBorder()),
      items: const [DropdownMenuItem(value: 'javascript', child: Text('JavaScript')), DropdownMenuItem(value: 'python', child: Text('Python'))],
      onChanged: (v) => setState(() => _language = v ?? 'javascript')),
    const SizedBox(height: 10),
    TextField(controller: _prompt, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: '¿Qué quieres crear o modificar?', border: OutlineInputBorder())),
    const SizedBox(height: 10),
    TextField(controller: _context, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Contexto opcional', border: OutlineInputBorder())),
    const SizedBox(height: 10),
    FilledButton.icon(onPressed: _generating ? null : _generate, icon: _generating ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome), label: Text(_generating ? 'Generando…' : 'Generar con Qwen')),
    if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(_message!, style: const TextStyle(fontWeight: FontWeight.w600))),
    if (_model != null) Text('Modelo: ' + _model!, style: Theme.of(context).textTheme.bodySmall),
    const SizedBox(height: 12), const Text('Editor de código', style: TextStyle(fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    TextField(controller: _code, minLines: 12, maxLines: 24, autocorrect: false, enableSuggestions: false, keyboardType: TextInputType.multiline,
      style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
      decoration: const InputDecoration(hintText: '// La propuesta aparecerá aquí. Puedes revisarla y editarla.', border: OutlineInputBorder(), alignLabelWithHint: true)),
    const SizedBox(height: 10),
    OutlinedButton.icon(onPressed: _preparing || _executing || _code.text.trim().isEmpty || _approvalId != null ? null : _prepare,
      icon: const Icon(Icons.verified_user_outlined), label: Text(_preparing ? 'Preparando…' : 'Revisar y preparar ejecución')),
    const Text('Solo staging. Sandbox sin red ni acceso a secretos. Aprobación de un solo uso; caduca en cinco minutos.'),
    if (_executing) const LinearProgressIndicator(),
    if (_execution != null) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Resultado: ' + (_execution!['status'] ?? 'sin estado').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
      if (_execution!['exit_code'] != null) Text('Código de salida: ' + _execution!['exit_code'].toString()),
      if (_execution!['stdout'] != null) SelectableText(_execution!['stdout'].toString()),
      if (_execution!['stderr'] != null) SelectableText('stderr: ' + _execution!['stderr'].toString()),
      if (_execution!['error'] != null) Text('Error: ' + _execution!['error'].toString()),
    ]))),
  ]);

  Widget _repoTab() => Column(children: [
    Padding(padding: const EdgeInsets.all(12), child: Row(children: [
      Expanded(child: SegmentedButton<String>(segments: const [ButtonSegment(value: 'github', label: Text('GitHub')), ButtonSegment(value: 'gitlab', label: Text('GitLab'))],
        selected: {_provider}, onSelectionChanged: (s) { setState(() => _provider = s.first); if (_connected[_provider] == true) _loadRepos(); })),
      IconButton(onPressed: _loadingRepos ? null : _loadRepos, icon: const Icon(Icons.refresh)),
    ])),
    if (_connected[_provider] != true)
      Expanded(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Conecta ' + _provider + ' para listar repositorios.'), const SizedBox(height: 8),
        FilledButton.tonal(onPressed: () => _connect(_provider), child: const Text('Conectar cuenta')),
      ])))
    else if (_loadingRepos) const Expanded(child: Center(child: CircularProgressIndicator()))
    else if (_repos.isEmpty) const Expanded(child: Center(child: Text('No hay repositorios para mostrar.')))
    else Expanded(child: ListView.separated(itemCount: _repos.length, separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (ctx, i) => ListTile(leading: const Icon(Icons.folder_outlined), title: Text(_repoName(_repos[i])),
        subtitle: Text((_repos[i]['default_branch'] ?? 'rama predeterminada no indicada').toString()),
        onTap: () => setState(() => _message = 'Repositorio seleccionado: ' + _repoName(_repos[i]) + '. La edición remota requiere completar las operaciones de escritura para este proveedor.'),
      ))),
  ]);
}
