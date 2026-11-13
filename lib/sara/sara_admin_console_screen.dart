import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Staging-only administrator console. Authorization is enforced by the Worker.
class SaraAdminConsoleScreen extends StatefulWidget {
  const SaraAdminConsoleScreen({super.key, required this.uid, this.baseUri, this.client, this.tokenProvider});
  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  static const stagingUrl = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  @override
  State<SaraAdminConsoleScreen> createState() => _SaraAdminConsoleScreenState();
}

class _SaraAdminConsoleScreenState extends State<SaraAdminConsoleScreen> with SingleTickerProviderStateMixin {
  late final Uri _base = widget.baseUri ?? Uri.parse(SaraAdminConsoleScreen.stagingUrl);
  late final http.Client _client = widget.client ?? http.Client();
  late final TabController _tabs = TabController(length: 2, vsync: this);
  bool _loading = false;
  String? _error;
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _providers = [];
  List<Map<String, dynamic>> _audit = [];
  List<Map<String, dynamic>> _edgeAudit = [];
  List<Map<String, dynamic>> _functions = [];
  String? _functionsError;
  bool _deploying = false;
  final _functionSlug = TextEditingController();
  final _functionSource = TextEditingController(
    text: 'Deno.serve(async (_request: Request) => {\n  return new Response("Hello from Sara Staging");\n});',
  );

  @override
  void initState() { super.initState(); _refresh(); _refreshFunctions(); _refreshEdgeAudit(); }
  @override
  void dispose() { _tabs.dispose(); _functionSlug.dispose(); _functionSource.dispose(); if (widget.client == null) _client.close(); super.dispose(); }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isEmpty) throw StateError('Sesión no válida.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) throw StateError('Inicia sesión con la cuenta administradora.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return token;
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    if (_base.scheme != 'https' || _base.host != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' || _base.userInfo.isNotEmpty) {
      throw StateError('El panel solo puede conectarse a Sara Staging.');
    }
    final token = await _token();
    final uri = _base.resolve(path);
    final headers = <String, String>{'accept':'application/json','authorization':'Bearer $token',if(body != null) 'content-type':'application/json'};
    late http.Response response;
    if (method == 'POST') {
      response = await _client.post(uri, headers: headers, body: jsonEncode(body)).timeout(const Duration(seconds: 30));
    } else if (method == 'PATCH') {
      response = await _client.patch(uri, headers: headers, body: jsonEncode(body)).timeout(const Duration(seconds: 30));
    } else {
      response = await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta inválida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError((decoded['error'] as String?) ?? 'request_failed');
    }
    return decoded;
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _request('/v1/admin/signup-providers'),
        _request('/v1/admin/signup-providers/stats'),
        _request('/v1/admin/signup-providers/audit?limit=30'),
      ]);
      final rows = results[0]['providers'];
      final events = results[2]['audit'];
      if (rows is! List || events is! List || results[1]['stats'] is! Map<String,dynamic>) {
        throw StateError('Datos incompletos del servidor.');
      }
      if (!mounted) return;
      setState(() {
        _providers = rows.whereType<Map<String,dynamic>>().toList();
        _audit = events.whereType<Map<String,dynamic>>().toList();
        _stats = results[1]['stats'] as Map<String,dynamic>;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }


  Future<void> _refreshFunctions() async {
    try {
      final result = await _request('/v1/admin/edge-functions');
      final rows = result['functions'];
      if (rows is! List) throw StateError('Lista de funciones inválida.');
      if (!mounted) return;
      setState(() {
        _functions = rows.whereType<Map<String,dynamic>>().toList();
        _functionsError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _functionsError = error.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _refreshEdgeAudit() async {
    try {
      final result = await _request('/v1/admin/edge-functions/audit');
      final rows = result['audit'];
      if (rows is List && mounted) {
        setState(() => _edgeAudit = rows.whereType<Map<String,dynamic>>().toList());
      }
    } catch (_) {
      // The separate audit feed is optional while the staging migration is pending.
    }
  }

  Future<void> _deployFunction() async {
    final slug = _functionSlug.text.trim();
    final source = _functionSource.text;
    if (!RegExp(r'^[a-z][a-z0-9-]{1,39}
    final id = TextEditingController(text: current?['id'] as String? ?? '');
    final label = TextEditingController(text: current?['label'] as String? ?? '');
    final category = TextEditingController(text: current?['category'] as String? ?? 'website');
    final hosts = TextEditingController(text: ((current?['allowed_hosts'] as List?) ?? const []).join(','));
    final markers = TextEditingController(text: ((current?['success_markers'] as List?) ?? const []).join('\n'));
    final order = TextEditingController(text: (current?['sort_order'] ?? 100).toString());
    var enabled = current?['enabled'] == true;
    var verification = current?['verification_enabled'] == true;
    var status = current?['adapter_status'] as String? ?? 'guided_only';
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => AlertDialog(
        title: Text(current == null ? 'Agregar sitio' : 'Editar sitio'),
        content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller:id, enabled:current == null, decoration:const InputDecoration(labelText:'ID único (ej. google_drive)')),
          TextField(controller:label, decoration:const InputDecoration(labelText:'Nombre')),
          TextField(controller:category, decoration:const InputDecoration(labelText:'Categoría')),
          TextField(controller:hosts, maxLines:2, decoration:const InputDecoration(labelText:'Dominios exactos separados por coma', helperText:'Sin https://, rutas ni comodines')),
          TextField(controller:markers, maxLines:3, decoration:const InputDecoration(labelText:'Señales de verificación, una por línea')),
          TextField(controller:order, keyboardType:TextInputType.number, decoration:const InputDecoration(labelText:'Orden')),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Habilitado'),value:enabled,onChanged:(v)=>update(()=>enabled=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Verificación automática'),value:verification,onChanged:(v)=>update(()=>verification=v)),
          DropdownButtonFormField<String>(
            value:status, decoration:const InputDecoration(labelText:'Estado del adaptador'),
            items:const [DropdownMenuItem(value:'guided_only',child:Text('Solo guiado')),DropdownMenuItem(value:'candidate',child:Text('Candidato'))],
            onChanged:(v){if(v!=null) update(()=>status=v);},
          ),
        ]))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Guardar')),
        ],
      ),
    ));
    if (accepted == true) {
      try {
        final hostList = hosts.text.split(',').map((v)=>v.trim().toLowerCase()).where((v)=>v.isNotEmpty).toList();
        final markerList = markers.text.split('\n').map((v)=>v.trim()).where((v)=>v.isNotEmpty).toList();
        final sort = int.tryParse(order.text.trim());
        if (sort == null) throw StateError('El orden debe ser un número entero.');
        final payload = <String,dynamic>{
          'id':id.text.trim(),'label':label.text.trim(),'category':category.text.trim(),
          'allowed_hosts':hostList,'success_markers':markerList,'enabled':enabled,
          'verification_enabled':verification,'adapter_status':status,'sort_order':sort,
        };
        final path = current == null ? '/v1/admin/signup-providers' : '/v1/admin/signup-providers/' + Uri.encodeComponent(id.text.trim());
        await _request(path,method:current == null ? 'POST':'PATCH',body:payload);
        await _refresh();
        if (mounted) _notice('Catálogo actualizado.');
      } catch(e) {
        if (mounted) setState(()=>_error=e.toString().replaceFirst('Bad state: ',''));
      }
    }
    id.dispose(); label.dispose(); category.dispose(); hosts.dispose(); markers.dispose(); order.dispose();
  }

  void _notice(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));

  Widget _statsCard(String label, String key) => Expanded(child:Card(child:Padding(
    padding:const EdgeInsets.all(8), child:Column(children:[
      Text((_stats[key] ?? 0).toString(),style:Theme.of(context).textTheme.headlineSmall),
      Text(label,textAlign:TextAlign.center),
    ]),
  )));

  Widget _sites() => ListView(padding:const EdgeInsets.all(16),children:[
    Row(children:[_statsCard('Total','total'),_statsCard('Activos','active'),_statsCard('Desactivados','disabled')]),
    const SizedBox(height:8),
    Row(children:[
      Expanded(child:Text('Catálogo de sitios',style:Theme.of(context).textTheme.titleLarge)),
      FilledButton.icon(onPressed:()=>_edit(),icon:const Icon(Icons.add),label:const Text('Agregar')),
    ]),
    ..._providers.map((p) {
      final domains = (p['allowed_hosts'] as List? ?? const []).whereType<String>().join(', ');
      final active = p['enabled'] == true;
      return Card(child:ListTile(
        leading:Icon(active?Icons.public:Icons.public_off,color:active?Colors.greenAccent:Colors.white54),
        title:Text((p['label'] as String?) ?? 'Sitio'),
        subtitle:Text(domains + '\n' + (p['category'] ?? 'website').toString() + ' · ' + (p['adapter_status'] ?? 'guided_only').toString()),
        isThreeLine:true,
        trailing:IconButton(tooltip:'Editar',icon:const Icon(Icons.edit_outlined),onPressed:()=>_edit(current:p)),
      ));
    }),
    const Padding(padding:EdgeInsets.only(top:12),child:Text('Desactiva sitios en lugar de borrarlos para conservar auditoría. Agregar un proveedor al catálogo no autoriza automáticamente un nuevo dominio en el navegador.',style:TextStyle(color:Colors.white70))),
    const SizedBox(height:16),
    Text('Registro de actividad',style:Theme.of(context).textTheme.titleMedium),
    ..._audit.map((e)=>ListTile(
      leading:const Icon(Icons.history),
      title:Text((e['action'] ?? 'acción').toString() + ' · ' + (e['provider_id'] ?? '').toString()),
      subtitle:Text((e['actor_uid'] ?? 'admin').toString() + ' · ' + (e['created_at'] ?? '').toString()),
    )),
  ]);

  Widget _edgeFunctions() => ListView(padding: const EdgeInsets.all(16), children: [
    Row(children: [
      Expanded(child: Text('Supabase · Sara-Staging', style: Theme.of(context).textTheme.titleLarge)),
      IconButton(tooltip: 'Actualizar funciones', onPressed: _refreshFunctions, icon: const Icon(Icons.refresh)),
    ]),
    if (_functionsError != null)
      Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_functionsError!, style: const TextStyle(color: Colors.orangeAccent)))),
    if (_functions.isEmpty)
      const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('No hay funciones visibles o falta configurar SUPABASE_MANAGEMENT_TOKEN en el Worker de staging.'))),
    ..._functions.map((fn) => Card(child: ListTile(
      leading: const Icon(Icons.functions),
      title: Text((fn['name'] ?? fn['slug'] ?? 'Edge Function').toString()),
      subtitle: Text('Estado: ' + (fn['status'] ?? 'desconocido').toString() + ' · versión ' + (fn['version'] ?? '—').toString()),
      onTap: () => setState(() => _functionSlug.text = (fn['slug'] ?? '').toString()),
    ))),
    const SizedBox(height: 12),
    Text('Crear o actualizar función', style: Theme.of(context).textTheme.titleMedium),
    TextField(controller: _functionSlug, decoration: const InputDecoration(labelText: 'Nombre / slug')),
    const SizedBox(height: 8),
    TextField(
      controller: _functionSource,
      minLines: 10,
      maxLines: 18,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.multiline,
      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      decoration: const InputDecoration(
        labelText: 'Código TypeScript · index.ts',
        alignLabelWithHint: true,
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 8),
    FilledButton.icon(
      onPressed: _deploying ? null : _deployFunction,
      icon: _deploying ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.rocket_launch),
      label: Text(_deploying ? 'Desplegando…' : 'Revisar y desplegar'),
    ),
    const Text(
      'Solo despliega un archivo index.ts autocontenido en el proyecto de staging. No admite imports relativos ni secretos desde el editor. JWT obligatorio. Cada despliegue requiere confirmación.',
      style: TextStyle(color: Colors.white70),
    ),
    const SizedBox(height: 16),
    const Text('Auditoría de despliegues', style: TextStyle(fontWeight: FontWeight.w700)),
    ..._edgeAudit.map((e) => ListTile(
      dense: true,
      leading: const Icon(Icons.history),
      title: Text((e['function_slug'] ?? '').toString() + ' · ' + (e['result_status'] ?? '').toString()),
      subtitle: Text((e['actor_uid'] ?? '').toString() + ' · SHA-256 ' + (e['source_sha256'] ?? '').toString() + ' · ' + (e['created_at'] ?? '').toString()),
    )),
  ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(
      title:const Text('Sara · Administración'),
      actions:[IconButton(tooltip:'Actualizar',onPressed:_loading?null:_refresh,icon:const Icon(Icons.refresh))],
      bottom:TabBar(controller:_tabs,tabs:const[
        Tab(icon:Icon(Icons.language),text:'Sitios'),
        Tab(icon:Icon(Icons.functions),text:'Edge Functions'),
      ]),
    ),
    body:Column(children:[
      if(_loading) const LinearProgressIndicator(),
      if(_error != null) Material(
        color:Theme.of(context).colorScheme.errorContainer,
        child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[
          Expanded(child:Text(_error!)),
          IconButton(onPressed:()=>setState(()=>_error=null),icon:const Icon(Icons.close)),
        ])),
      ),
      Expanded(child:TabBarView(controller:_tabs,children:[_sites(),_edgeFunctions()])),
    ]),
  );
}
).hasMatch(slug)) {
      setState(() => _functionsError = 'El ID debe usar minúsculas, números y guiones (2–40 caracteres).');
      return;
    }
    if (source.trim().isEmpty || !source.contains('Deno.serve(')) {
      setState(() => _functionsError = 'Incluye una función Deno.serve() válida.');
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar despliegue'),
        content: Text('Vas a desplegar "$slug" en el proyecto Supabase Sara-Staging. Si ya existe, se actualizará. La verificación JWT seguirá activada.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Desplegar')),
        ],
      ),
    );
    if (approved != true) return;
    setState(() { _deploying = true; _functionsError = null; });
    try {
      await _request('/v1/admin/edge-functions/deploy', method: 'POST', body: {
        'slug': slug,
        'source': source,
        'confirm_deploy': true,
      });
      await _refreshFunctions();
      await _refreshEdgeAudit();
      if (mounted) _notice('Despliegue completado en Sara-Staging.');
    } catch (error) {
      if (mounted) setState(() => _functionsError = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _deploying = false);
    }
  }

  Future<void> _edit({Map<String,dynamic>? current}) async {
    final id = TextEditingController(text: current?['id'] as String? ?? '');
    final label = TextEditingController(text: current?['label'] as String? ?? '');
    final category = TextEditingController(text: current?['category'] as String? ?? 'website');
    final hosts = TextEditingController(text: ((current?['allowed_hosts'] as List?) ?? const []).join(','));
    final markers = TextEditingController(text: ((current?['success_markers'] as List?) ?? const []).join('\n'));
    final order = TextEditingController(text: (current?['sort_order'] ?? 100).toString());
    var enabled = current?['enabled'] == true;
    var verification = current?['verification_enabled'] == true;
    var status = current?['adapter_status'] as String? ?? 'guided_only';
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => AlertDialog(
        title: Text(current == null ? 'Agregar sitio' : 'Editar sitio'),
        content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller:id, enabled:current == null, decoration:const InputDecoration(labelText:'ID único (ej. google_drive)')),
          TextField(controller:label, decoration:const InputDecoration(labelText:'Nombre')),
          TextField(controller:category, decoration:const InputDecoration(labelText:'Categoría')),
          TextField(controller:hosts, maxLines:2, decoration:const InputDecoration(labelText:'Dominios exactos separados por coma', helperText:'Sin https://, rutas ni comodines')),
          TextField(controller:markers, maxLines:3, decoration:const InputDecoration(labelText:'Señales de verificación, una por línea')),
          TextField(controller:order, keyboardType:TextInputType.number, decoration:const InputDecoration(labelText:'Orden')),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Habilitado'),value:enabled,onChanged:(v)=>update(()=>enabled=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Verificación automática'),value:verification,onChanged:(v)=>update(()=>verification=v)),
          DropdownButtonFormField<String>(
            value:status, decoration:const InputDecoration(labelText:'Estado del adaptador'),
            items:const [DropdownMenuItem(value:'guided_only',child:Text('Solo guiado')),DropdownMenuItem(value:'candidate',child:Text('Candidato'))],
            onChanged:(v){if(v!=null) update(()=>status=v);},
          ),
        ]))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Guardar')),
        ],
      ),
    ));
    if (accepted == true) {
      try {
        final hostList = hosts.text.split(',').map((v)=>v.trim().toLowerCase()).where((v)=>v.isNotEmpty).toList();
        final markerList = markers.text.split('\n').map((v)=>v.trim()).where((v)=>v.isNotEmpty).toList();
        final sort = int.tryParse(order.text.trim());
        if (sort == null) throw StateError('El orden debe ser un número entero.');
        final payload = <String,dynamic>{
          'id':id.text.trim(),'label':label.text.trim(),'category':category.text.trim(),
          'allowed_hosts':hostList,'success_markers':markerList,'enabled':enabled,
          'verification_enabled':verification,'adapter_status':status,'sort_order':sort,
        };
        final path = current == null ? '/v1/admin/signup-providers' : '/v1/admin/signup-providers/' + Uri.encodeComponent(id.text.trim());
        await _request(path,method:current == null ? 'POST':'PATCH',body:payload);
        await _refresh();
        if (mounted) _notice('Catálogo actualizado.');
      } catch(e) {
        if (mounted) setState(()=>_error=e.toString().replaceFirst('Bad state: ',''));
      }
    }
    id.dispose(); label.dispose(); category.dispose(); hosts.dispose(); markers.dispose(); order.dispose();
  }

  void _notice(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));

  Widget _statsCard(String label, String key) => Expanded(child:Card(child:Padding(
    padding:const EdgeInsets.all(8), child:Column(children:[
      Text((_stats[key] ?? 0).toString(),style:Theme.of(context).textTheme.headlineSmall),
      Text(label,textAlign:TextAlign.center),
    ]),
  )));

  Widget _sites() => ListView(padding:const EdgeInsets.all(16),children:[
    Row(children:[_statsCard('Total','total'),_statsCard('Activos','active'),_statsCard('Desactivados','disabled')]),
    const SizedBox(height:8),
    Row(children:[
      Expanded(child:Text('Catálogo de sitios',style:Theme.of(context).textTheme.titleLarge)),
      FilledButton.icon(onPressed:()=>_edit(),icon:const Icon(Icons.add),label:const Text('Agregar')),
    ]),
    ..._providers.map((p) {
      final domains = (p['allowed_hosts'] as List? ?? const []).whereType<String>().join(', ');
      final active = p['enabled'] == true;
      return Card(child:ListTile(
        leading:Icon(active?Icons.public:Icons.public_off,color:active?Colors.greenAccent:Colors.white54),
        title:Text((p['label'] as String?) ?? 'Sitio'),
        subtitle:Text(domains + '\n' + (p['category'] ?? 'website').toString() + ' · ' + (p['adapter_status'] ?? 'guided_only').toString()),
        isThreeLine:true,
        trailing:IconButton(tooltip:'Editar',icon:const Icon(Icons.edit_outlined),onPressed:()=>_edit(current:p)),
      ));
    }),
    const Padding(padding:EdgeInsets.only(top:12),child:Text('Desactiva sitios en lugar de borrarlos para conservar auditoría. Agregar un proveedor al catálogo no autoriza automáticamente un nuevo dominio en el navegador.',style:TextStyle(color:Colors.white70))),
    const SizedBox(height:16),
    Text('Registro de actividad',style:Theme.of(context).textTheme.titleMedium),
    ..._audit.map((e)=>ListTile(
      leading:const Icon(Icons.history),
      title:Text((e['action'] ?? 'acción').toString() + ' · ' + (e['provider_id'] ?? '').toString()),
      subtitle:Text((e['actor_uid'] ?? 'admin').toString() + ' · ' + (e['created_at'] ?? '').toString()),
    )),
  ]);

  Widget _edgeFunctions() => ListView(padding:const EdgeInsets.all(16),children:const [
    Card(child:Padding(padding:EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(Icons.functions,size:36),
      SizedBox(height:12),
      Text('Editor de Supabase Edge Functions',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      SizedBox(height:8),
      Text('Preparación pendiente. El editor y el despliegue remoto no se habilitan hasta configurar una credencial Supabase Management API como secreto exclusivo de Sara Staging.'),
      SizedBox(height:8),
      Text('La primera versión quedará bloqueada al proyecto Supabase de staging. Las credenciales nunca se enviarán a Flutter. Cada despliegue requerirá revisión del código y confirmación explícita.'),
      SizedBox(height:8),
      Text('Estado: no configurado. No se ha creado ni desplegado ninguna Edge Function.',style:TextStyle(color:Colors.orangeAccent)),
    ]))),
    Card(child:Padding(padding:EdgeInsets.all(16),child:Text('El registro de despliegues tendrá autor, nombre de función, hash del código y resultado.'))),
  ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(
      title:const Text('Sara · Administración'),
      actions:[IconButton(tooltip:'Actualizar',onPressed:_loading?null:_refresh,icon:const Icon(Icons.refresh))],
      bottom:TabBar(controller:_tabs,tabs:const[
        Tab(icon:Icon(Icons.language),text:'Sitios'),
        Tab(icon:Icon(Icons.functions),text:'Edge Functions'),
      ]),
    ),
    body:Column(children:[
      if(_loading) const LinearProgressIndicator(),
      if(_error != null) Material(
        color:Theme.of(context).colorScheme.errorContainer,
        child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[
          Expanded(child:Text(_error!)),
          IconButton(onPressed:()=>setState(()=>_error=null),icon:const Icon(Icons.close)),
        ])),
      ),
      Expanded(child:TabBarView(controller:_tabs,children:[_sites(),_edgeFunctions()])),
    ]),
  );
}
