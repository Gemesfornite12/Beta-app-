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
  final _fileEditor = TextEditingController(), _commitMessage = TextEditingController(text: 'Update with Sara Code');
  final Map<String, bool> _connected = {'github': false, 'gitlab': false};
  final List<Map<String, dynamic>> _repos = [];
  String _provider = 'github', _language = 'javascript';
  String? _model, _message, _error, _approvalId, _codeHash;
  Map<String, dynamic>? _execution, _selectedRepo;
  List<Map<String, dynamic>> _tree = [], _branches = [];
  String _repoPath = '', _branch = '', _filePath = '', _fileOriginal = '';
  String? _fileLastCommitId, _commitUrl;
  bool _loadingTree = false, _loadingFile = false, _savingFile = false;
  bool _loading = false, _loadingRepos = false, _generating = false, _preparing = false, _executing = false;

  @override
  void initState() { super.initState(); _code.addListener(_onEditorChanged); _fileEditor.addListener(_onEditorChanged); _refresh(); }

  void _onEditorChanged() { if (mounted) setState(() {}); }
  @override
  void dispose() {
    _code.removeListener(_onEditorChanged); _fileEditor.removeListener(_onEditorChanged);
    _tabs.dispose(); _prompt.dispose(); _context.dispose(); _code.dispose(); _fileEditor.dispose(); _commitMessage.dispose();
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

  Future<Map<String, dynamic>> _api(String path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? extraHeaders}) async {
    const hosts = {'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev', 'ai-agent-ultimate.gonzalez24029.workers.dev'};
    if (widget.baseUri.scheme != 'https' || !hosts.contains(widget.baseUri.host)) throw StateError('Servidor no permitido.');
    final h = <String, String>{'accept': 'application/json', 'authorization': 'Bearer ' + await _token(), if (body != null) 'content-type': 'application/json', ...?extraHeaders};
    final uri = widget.baseUri.resolve(path);
    final r = method == 'POST'
      ? await _http.post(uri, headers: h, body: jsonEncode(body)).timeout(const Duration(seconds: 120))
      : method == 'DELETE'
        ? await _http.delete(uri, headers: h).timeout(const Duration(seconds: 30))
        : method == 'PUT'
          ? await _http.put(uri, headers: h, body: jsonEncode(body)).timeout(const Duration(seconds: 120))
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


  String _repoProjectId(Map<String, dynamic> repo) => (repo['id'] ?? '').toString();
  List<String> _repoParts(Map<String, dynamic> repo) => (repo['full_name'] ?? '').toString().split('/');

  Future<void> _openRepository(Map<String, dynamic> repo) async {
    setState(() {
      _selectedRepo = repo; _repoPath = ''; _filePath = ''; _fileOriginal = '';
      _fileEditor.clear(); _branches = []; _tree = [];
      _branch = (repo['default_branch'] ?? '').toString(); _error = null;
    });
    await _loadRepositoryBranches();
  }

  Future<void> _loadRepositoryBranches() async {
    final repo = _selectedRepo;
    if (repo == null) return;
    setState(() { _loadingTree = true; _error = null; });
    try {
      final String path;
      if (_provider == 'github') {
        final parts = _repoParts(repo);
        if (parts.length != 2) throw StateError('Nombre de repositorio GitHub no válido.');
        path = '/v1/integrations/github/repositories/\${parts[0]}/\${parts[1]}/branches?per_page=100';
      } else {
        path = '/v1/integrations/gitlab/projects/\${_repoProjectId(repo)}/branches';
      }
      final data = await _api(path);
      if (data['branches'] is! List) throw StateError('El servidor no devolvió ramas.');
      _branches = (data['branches'] as List).whereType<Map<String, dynamic>>().toList();
      if (_branch.isEmpty && _branches.isNotEmpty) _branch = (_branches.first['name'] ?? '').toString();
      if (mounted) setState(() {});
      if (_branch.isNotEmpty) await _loadRepositoryTree();
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _loadingTree = false); }
  }

  Future<void> _loadRepositoryTree() async {
    final repo = _selectedRepo;
    if (repo == null || _branch.isEmpty) return;
    setState(() { _loadingTree = true; _error = null; _filePath = ''; });
    try {
      final String path;
      if (_provider == 'github') {
        final parts = _repoParts(repo);
        path = '/v1/integrations/github/repos/\${parts[0]}/\${parts[1]}/contents?path=\${Uri.encodeQueryComponent(_repoPath)}&ref=\${Uri.encodeQueryComponent(_branch)}';
      } else {
        path = '/v1/integrations/gitlab/projects/\${_repoProjectId(repo)}/tree?path=\${Uri.encodeQueryComponent(_repoPath)}&ref=\${Uri.encodeQueryComponent(_branch)}';
      }
      final data = await _api(path);
      if (data['items'] is! List) throw StateError('No se pudo leer la carpeta del repositorio.');
      _tree = (data['items'] as List).whereType<Map<String, dynamic>>().toList();
      if (mounted) setState(() {});
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _loadingTree = false); }
  }

  Future<void> _openRepositoryEntry(Map<String, dynamic> entry) async {
    final type = (entry['type'] ?? '').toString();
    final path = (entry['path'] ?? '').toString();
    if (path.isEmpty) return;
    if (type == 'dir' || type == 'tree') {
      setState(() { _repoPath = path; _filePath = ''; });
      await _loadRepositoryTree();
      return;
    }
    if (type != 'file' && type != 'blob') return;
    final repo = _selectedRepo;
    if (repo == null) return;
    setState(() { _loadingFile = true; _error = null; _filePath = path; });
    try {
      final String endpoint;
      if (_provider == 'github') {
        final parts = _repoParts(repo);
        endpoint = '/v1/integrations/github/repos/\${parts[0]}/\${parts[1]}/contents?path=\${Uri.encodeQueryComponent(path)}&ref=\${Uri.encodeQueryComponent(_branch)}';
      } else {
        endpoint = '/v1/integrations/gitlab/projects/\${_repoProjectId(repo)}/files?file_path=\${Uri.encodeQueryComponent(path)}&ref=\${Uri.encodeQueryComponent(_branch)}';
      }
      final data = await _api(endpoint);
      if (data['content'] is! String) throw StateError('El archivo no es texto compatible.');
      _fileOriginal = data['content'] as String;
      _fileEditor.text = _fileOriginal;
      _fileLastCommitId = _provider == 'github' ? data['sha'] as String? : data['last_commit_id'] as String?;
      _commitMessage.text = 'Update $path with Sara Code';
      if (mounted) setState(() {});
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _loadingFile = false); }
  }

  String _diffPreview(String before, String after) {
    final a = before.split('\n'), b = after.split('\n');
    final out = <String>[];
    final count = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < count && i < 500; i++) {
      if (i < a.length && i < b.length && a[i] == b[i]) {
        out.add('  \${a[i]}');
      } else {
        if (i < a.length) out.add('- \${a[i]}');
        if (i < b.length) out.add('+ \${b[i]}');
      }
    }
    if (count > 500) out.add('… diff truncado …');
    return out.join('\n');
  }

  Future<void> _saveRepositoryFile() async {
    final repo = _selectedRepo;
    final content = _fileEditor.text, message = _commitMessage.text.trim();
    if (repo == null || _filePath.isEmpty || content == _fileOriginal || message.isEmpty || _savingFile) return;
    if (_branch == (repo['default_branch'] ?? '').toString()) {
      setState(() => _error = 'No se permite guardar directamente en la rama principal. Selecciona una rama de trabajo.');
      return;
    }
    setState(() { _savingFile = true; _error = null; _commitUrl = null; });
    try {
      final Map<String, dynamic> approvalBody;
      if (_provider == 'github') {
        final parts = _repoParts(repo);
        approvalBody = {'owner': parts[0], 'repo': parts[1], 'path': _filePath, 'branch': _branch, 'content': content, 'message': message, if (_fileLastCommitId != null) 'sha': _fileLastCommitId};
      } else {
        approvalBody = {'project_id': _repoProjectId(repo), 'file_path': _filePath, 'branch': _branch, 'content': content, 'message': message, 'last_commit_id': _fileLastCommitId};
      }
      final approvalPath = _provider == 'github' ? '/v1/integrations/github/approvals' : '/v1/integrations/gitlab/approvals';
      final approval = await _api(approvalPath, method: 'POST', body: approvalBody);
      final id = approval['approval_id'];
      if (id is! String) throw StateError('El servidor no creó una aprobación válida.');
      final diff = _diffPreview(_fileOriginal, content);
      final yes = await showDialog<bool>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
        title: const Text('Revisar cambios antes de guardar'),
        content: SizedBox(width: 600, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Proveedor: \${_provider.toUpperCase()}'),
          Text('Repositorio: \${_repoName(repo)}'),
          Text('Rama: $_branch'), Text('Archivo: $_filePath'), Text('Commit: $message'),
          const SizedBox(height: 10), const Text('Diferencias ( - eliminado / + agregado ):', style: TextStyle(fontWeight: FontWeight.bold)),
          SelectableText(diff, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aprobar y guardar')),
        ],
      ));
      if (yes != true) {
        if (mounted) setState(() => _message = 'Guardado cancelado. No se envió ningún cambio.');
        return;
      }
      final key = 'sara-\${DateTime.now().microsecondsSinceEpoch}-\${id.substring(0, 8)}';
      final Map<String, dynamic> writeBody;
      final String writePath;
      if (_provider == 'github') {
        final parts = _repoParts(repo);
        writePath = '/v1/integrations/github/repos/\${parts[0]}/\${parts[1]}/contents?path=\${Uri.encodeQueryComponent(_filePath)}';
        writeBody = {'content': content, 'message': message, 'branch': _branch, 'sha': _fileLastCommitId, 'approval_id': id};
      } else {
        writePath = '/v1/integrations/gitlab/projects/\${_repoProjectId(repo)}/files';
        writeBody = {'file_path': _filePath, 'content': content, 'message': message, 'branch': _branch, 'last_commit_id': _fileLastCommitId, 'approval_id': id};
      }
      final saved = await _api(writePath, method: 'PUT', body: writeBody, extraHeaders: {'idempotency-key': key});
      _commitUrl = saved['commit_url'] as String?;
      _fileOriginal = content;
      if (mounted) setState(() => _message = 'Cambios guardados en $_branch. Commit confirmado por el proveedor.');
      await _openRepositoryEntry({'type': _provider == 'github' ? 'file' : 'blob', 'path': _filePath});
    } catch (e) { if (mounted) setState(() => _error = _err(e)); }
    finally { if (mounted) setState(() => _savingFile = false); }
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

  Widget _repoTab() {
    final selected = _selectedRepo;
    if (selected != null) {
      return Column(children: [
        Padding(padding: const EdgeInsets.all(10), child: Row(children: [
          IconButton(onPressed: () => setState(() { _selectedRepo = null; _filePath = ''; _tree.clear(); }), icon: const Icon(Icons.arrow_back)),
          Expanded(child: Text(_repoName(selected), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
          IconButton(onPressed: _loadRepositoryTree, icon: const Icon(Icons.refresh)),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: DropdownButtonFormField<String>(
          value: _branch.isEmpty ? null : _branch,
          decoration: const InputDecoration(labelText: 'Rama de trabajo', border: OutlineInputBorder()),
          items: _branches.map((b) => DropdownMenuItem(value: (b['name'] ?? '').toString(), child: Text((b['name'] ?? '').toString()))).toList(),
          onChanged: (v) { if (v != null) setState(() { _branch = v; _repoPath = ''; _filePath = ''; }); _loadRepositoryTree(); },
        )),
        if (_repoPath.isNotEmpty) ListTile(leading: const Icon(Icons.folder_open), title: Text(_repoPath), trailing: TextButton(onPressed: () {
          final parts = _repoPath.split('/')..removeLast();
          setState(() { _repoPath = parts.join('/'); }); _loadRepositoryTree();
        }, child: const Text('Subir'))),
        if (_loadingTree || _loadingFile) const LinearProgressIndicator(),
        Expanded(child: _filePath.isNotEmpty
          ? ListView(padding: const EdgeInsets.all(12), children: [
              Text(_filePath, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(controller: _fileEditor, minLines: 14, maxLines: 30, autocorrect: false, enableSuggestions: false,
                keyboardType: TextInputType.multiline, style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(border: OutlineInputBorder(), alignLabelWithHint: true)),
              const SizedBox(height: 8),
              TextField(controller: _commitMessage, decoration: const InputDecoration(labelText: 'Mensaje del commit', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              FilledButton.icon(onPressed: _savingFile || _fileEditor.text == _fileOriginal ? null : _saveRepositoryFile,
                icon: _savingFile ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined),
                label: Text(_savingFile ? 'Guardando…' : 'Revisar diferencias y guardar')),
              if (_commitUrl != null) TextButton(onPressed: () => launchUrl(Uri.parse(_commitUrl!), mode: LaunchMode.externalApplication), child: const Text('Abrir commit en GitHub/GitLab')),
            ])
          : ListView.separated(itemCount: _tree.length, separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final entry = _tree[i];
                final folder = entry['type'] == 'dir' || entry['type'] == 'tree';
                return ListTile(leading: Icon(folder ? Icons.folder_outlined : Icons.description_outlined),
                  title: Text((entry['name'] ?? entry['path'] ?? '').toString()),
                  subtitle: Text((entry['path'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(Icons.chevron_right), onTap: () => _openRepositoryEntry(entry));
              })),
      ]);
    }
    return Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: Row(children: [
        Expanded(child: SegmentedButton<String>(segments: const [ButtonSegment(value: 'github', label: Text('GitHub')), ButtonSegment(value: 'gitlab', label: Text('GitLab'))],
          selected: {_provider}, onSelectionChanged: (s) { setState(() { _provider = s.first; _selectedRepo = null; }); if (_connected[_provider] == true) _loadRepos(); })),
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
          trailing: const Icon(Icons.chevron_right), onTap: () => _openRepository(_repos[i])))),
    ]);
  }
}
