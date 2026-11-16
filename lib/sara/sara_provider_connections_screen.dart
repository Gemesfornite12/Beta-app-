import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// User-owned provider connections. Secrets are sent over HTTPS and never persisted locally.
class SaraProviderConnectionsScreen extends StatefulWidget {
  const SaraProviderConnectionsScreen({super.key, required this.uid, this.baseUri, this.client, this.tokenProvider});
  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  static const String apiBaseUrl = String.fromEnvironment('SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
  @override
  State<SaraProviderConnectionsScreen> createState() => _SaraProviderConnectionsScreenState();
}

class _SaraProviderConnectionsScreenState extends State<SaraProviderConnectionsScreen> {
  static const Map<String, String> providers = {
    'supabase': 'Supabase', 'github': 'GitHub', 'gitlab': 'GitLab', 'cloudflare': 'Cloudflare',
  };
  late final Uri baseUri = widget.baseUri ?? Uri.parse(SaraProviderConnectionsScreen.apiBaseUrl);
  late final http.Client client = widget.client ?? http.Client();
  final label = TextEditingController();
  final secret = TextEditingController();
  String provider = 'supabase';
  bool loading = true, saving = false, mailLoading = false;
  final Map<String,Map<String,dynamic>> mailAccounts = {};
  final Map<String,List<Map<String,dynamic>>> mailMessages = {};
  final Set<String> mailMessagesLoading = {};
  String? error, activeConnectionId;
  List<Map<String, dynamic>> connections = [], projects = [], candidates = [];
  final Set<String> savingProjects = {};

  @override
  void initState() { super.initState(); load(); loadMail(); }
  @override
  void dispose() {
    label.dispose(); secret.dispose();
    if (widget.client == null) client.close();
    super.dispose();
  }

  Future<String> authToken() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) throw StateError('Inicia sesión para continuar.');
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<Map<String, dynamic>> request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    const hosts = {'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev','ai-agent-ultimate.gonzalez24029.workers.dev'};
    if (baseUri.scheme != 'https' || !hosts.contains(baseUri.host) || baseUri.port != 443 ||
        baseUri.userInfo.isNotEmpty || baseUri.hasQuery || baseUri.hasFragment) {
      throw StateError('La dirección del servidor de Sara no está permitida.');
    }
    final token = await authToken();
    final headers = {'accept':'application/json','authorization':'Bearer $token',
      if (body != null) 'content-type':'application/json'};
    final uri = baseUri.resolve(path);
    final response = switch (method) {
      'POST' => await client.post(uri, headers: headers, body: jsonEncode(body)).timeout(const Duration(seconds:45)),
      'DELETE' => await client.delete(uri, headers: headers).timeout(const Duration(seconds:30)),
      _ => await client.get(uri, headers: headers).timeout(const Duration(seconds:30)),
    };
    dynamic value;
    try { value = jsonDecode(response.body); } on FormatException {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (value is! Map<String,dynamic>) throw StateError('Sara devolvió una respuesta inválida.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = value['error'] is String ? value['error'] as String : 'request_failed';
      throw StateError('Sara respondió: $code (\${response.statusCode}).');
    }
    return value;
  }

  List<Map<String,dynamic>> rows(dynamic value) => value is List
    ? value.whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList()
    : <Map<String,dynamic>>[];

  Future<void> load({bool showLoader = true}) async {
    if (showLoader && mounted) setState(() { loading = true; error = null; });
    try {
      final results = await Future.wait([request('/v1/control-plane/connections'),request('/v1/control-plane/projects')]);
      if (!mounted) return;
      setState(() { connections=rows(results[0]['connections']); projects=rows(results[1]['projects']); loading=false; });
    } catch(e) {
      if (mounted) setState(() { loading=false; error=e.toString().replaceFirst('Bad state: ',''); });
    }
  }

  String credentialType() => provider == 'cloudflare' ? 'api_key' : 'personal_access_token';
  String credentialHint() => switch(provider) {
    'supabase' => 'Personal Access Token de Supabase',
    'github' => 'Personal Access Token de GitHub',
    'gitlab' => 'Personal Access Token de GitLab (scope api)',
    'cloudflare' => 'API Token de Cloudflare',
    _ => 'Token',
  };

  Future<void> addConnection() async {
    final name=label.text.trim(), value=secret.text.trim();
    if(name.isEmpty || value.isEmpty || saving) { setState(()=>error='Completa el nombre y el token.'); return; }
    setState(()=>saving=true); 
    try {
      final result=await request('/v1/control-plane/connections',method:'POST',body:{
        'provider_id':provider,'label':name,'credential_type':credentialType(),'credential':value,
      });
      secret.clear();
      final connection=result['connection'];
      final id=connection is Map ? connection['id']?.toString() : null;
      if(id==null || id.isEmpty) throw StateError('La conexión no fue confirmada.');
      label.clear();
      await verifyAndDiscover(id);
      await load(showLoader:false);
      if(mounted) notice('Cuenta agregada y verificada.');
    } catch(e) {
      secret.clear();
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    } finally { if(mounted) setState(()=>saving=false); }
  }

  Future<void> verifyAndDiscover(String id) async {
    await request('/v1/control-plane/connections/$id/verify',method:'POST',body:{});
    final result=await request('/v1/control-plane/available-projects?connection_id=$id');
    if(mounted) setState(() { activeConnectionId = id; candidates = rows(result['projects']); });
  }
  Future<void> showProjects(String id) async {
    setState(() { activeConnectionId = id; candidates = []; error = null; });
    try { await verifyAndDiscover(id); }
    catch(e) { if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ','')); }
  }
  Future<void> selectProject(Map<String,dynamic> item) async {
    final id=activeConnectionId, external=item['external_project_id']?.toString();
    if(id==null || external==null || savingProjects.contains(external)) return;
    setState(()=>savingProjects.add(external));
    try {
      await request('/v1/control-plane/projects',method:'POST',body:{
        'connection_id':id,'external_project_id':external,
        'display_name':item['display_name']?.toString() ?? external,
        if(item['region'] is String) 'region':item['region'],
      });
      await load(showLoader:false);
      if(mounted) notice('Proyecto agregado a tus proyectos seleccionados.');
    } catch(e) { if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ','')); }
    finally { if(mounted) setState(()=>savingProjects.remove(external)); }
  }
  Future<void> loadMail() async {
    if (mounted) setState(() => mailLoading = true);
    try {
      final results = await Future.wait([
        request('/v1/mail/gmail'), request('/v1/mail/outlook'),
      ]);
      if (!mounted) return;
      setState(() {
        mailAccounts['gmail'] = results[0];
        mailAccounts['outlook'] = results[1];
        mailLoading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        mailLoading = false;
        error = e.toString().replaceFirst('Bad state: ','');
      });
    }
  }

  Future<void> connectMail(String provider) async {
    try {
      final result = await request('/v1/mail/$provider/connect', method:'POST', body:{});
      final raw = result['authorization_url'];
      if (raw is! String) throw StateError('Sara no devolvió el enlace de autorización.');
      final uri = Uri.tryParse(raw);
      if (uri == null || uri.scheme != 'https') throw StateError('El enlace de autorización no es válido.');
      if (!await launchUrl(uri, mode:LaunchMode.externalApplication)) {
        throw StateError('No se pudo abrir la autorización oficial.');
      }
      if (mounted) notice('Completa la autorización en Google o Microsoft y vuelve a Sara.');
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Bad state: ',''));
    }
  }

  Future<void> loadMailMessages(String provider) async {
    if (!mounted || mailMessagesLoading.contains(provider)) return;
    setState(() => mailMessagesLoading.add(provider));
    try {
      final result = await request('/v1/mail/$provider/messages');
      final value = result['messages'];
      if (!mounted) return;
      setState(() {
        mailMessages[provider] = value is List
          ? value.whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList()
          : <Map<String,dynamic>>[];
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Bad state: ',''));
    } finally {
      if (mounted) setState(() => mailMessagesLoading.remove(provider));
    }
  }

  Future<void> disconnectMail(String provider) async {
    try {
      await request('/v1/mail/$provider', method:'DELETE');
      await loadMail();
      if (mounted) notice('Cuenta de correo desconectada.');
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Bad state: ',''));
    }
  }

  Future<void> openMailSignup(String provider) async {
    final uri = Uri.parse(provider == 'gmail'
      ? 'https://accounts.google.com/signup'
      : 'https://signup.live.com/');
    if (!await launchUrl(uri, mode:LaunchMode.externalApplication) && mounted) {
      setState(() => error = 'No se pudo abrir el registro oficial.');
    }
  }

  Widget mailCard(String provider, String title) {
    final account = mailAccounts[provider] ?? const <String,dynamic>{};
    final connected = account['connected'] == true;
    final email = account['account']?.toString();
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          const Icon(Icons.email_outlined), const SizedBox(width:8),
          Expanded(child:Text(title,style:const TextStyle(fontWeight:FontWeight.w600))),
          Chip(label:Text(connected ? 'Conectado' : 'No conectado')),
        ]),
        if (connected && email != null) Text(email,style:const TextStyle(color:Colors.white70)),
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:4,children:[
          OutlinedButton.icon(
            onPressed:mailLoading ? null : () => connectMail(provider),
            icon:const Icon(Icons.link),label:Text(connected ? 'Volver a autorizar' : 'Conectar')),
          if (connected) TextButton(
            onPressed:() => disconnectMail(provider),child:const Text('Desconectar')),
          if (connected) OutlinedButton.icon(
            onPressed:mailMessagesLoading.contains(provider)?null:() => loadMailMessages(provider),
            icon:mailMessagesLoading.contains(provider)
              ? const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2))
              : const Icon(Icons.mark_email_unread_outlined),
            label:const Text('Ver correos recientes')),
          TextButton.icon(
            onPressed:() => openMailSignup(provider),
            icon:const Icon(Icons.open_in_new),label:const Text('Crear cuenta')),
        ]),
        for (final message in (mailMessages[provider] ?? const <Map<String,dynamic>>[]))
          ListTile(
            contentPadding:EdgeInsets.zero,
            leading:const Icon(Icons.mail_outline),
            title:Text(message['subject']?.toString().isNotEmpty == true
              ? message['subject'].toString() : 'Sin asunto',maxLines:2,overflow:TextOverflow.ellipsis),
            subtitle:Text([
              if (message['from'] is String) message['from'].toString(),
              if (message['snippet'] is String) message['snippet'].toString(),
              if (message['date'] is String) message['date'].toString(),
            ].join(' · '),maxLines:3,overflow:TextOverflow.ellipsis),
          ),
      ])));
  }

  void notice(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(value)));
  List<Map<String,dynamic>> selectedFor(String id) => projects.where((p)=>p['connection_id']==id).toList();

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: ()=>load(showLoader:false),
    child: ListView(padding:const EdgeInsets.all(16),children:[
      const Text('Tus conexiones',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
      const SizedBox(height:8),
      const Text('Conecta tus propias cuentas. Sara solo podrá acceder a los proyectos permitidos por esas cuentas.',
        style:TextStyle(color:Colors.white70)),
      const SizedBox(height:16),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Agregar proveedor',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(value:provider,decoration:const InputDecoration(labelText:'Proveedor'),
          items:providers.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),
          onChanged:saving?null:(v){if(v!=null)setState(()=>provider=v);}),
        const SizedBox(height:10),
        TextField(controller:label,decoration:const InputDecoration(labelText:'Nombre de la conexión',hintText:'Mi cuenta personal')),
        const SizedBox(height:10),
        TextField(controller:secret,obscureText:true,autocorrect:false,enableSuggestions:false,
          decoration:InputDecoration(labelText:credentialHint(),helperText:'No se guarda en el teléfono; se transmite por HTTPS.',
            suffixIcon:IconButton(icon:const Icon(Icons.clear),tooltip:'Limpiar token',onPressed:secret.clear))),
        const SizedBox(height:12),
        FilledButton.icon(onPressed:saving?null:addConnection,
          icon:saving?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.link),
          label:Text(saving?'Conectando…':'Conectar y verificar')),
        const SizedBox(height:6),
        const Text('Usa tokens oficiales con permisos mínimos. Nunca pegues tus tokens en el chat.',
          style:TextStyle(fontSize:12,color:Colors.white60)),
      ]))),
      if(error!=null) Card(color:Theme.of(context).colorScheme.errorContainer,
        child:Padding(padding:const EdgeInsets.all(12),child:Text(error!))),
      const Text('Correo electrónico',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
      const SizedBox(height:6),
      const Text('Conecta una cuenta existente o abre el registro oficial. Sara solo leerá mensajes con tu autorización.',
        style:TextStyle(fontSize:12,color:Colors.white60)),
      if(mailLoading) const LinearProgressIndicator(),
      mailCard('gmail','Gmail'),
      mailCard('outlook','Outlook'),
      Align(alignment:Alignment.centerRight,child:TextButton.icon(
        onPressed:mailLoading?null:loadMail,icon:const Icon(Icons.refresh),label:const Text('Actualizar correo'))),
      const Divider(height:24),
      Row(children:[const Expanded(child:Text('Cuentas conectadas',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600))),
        IconButton(onPressed:loading?null:()=>load(),icon:const Icon(Icons.refresh))]),
      if(loading) const Center(child:Padding(padding:EdgeInsets.all(20),child:CircularProgressIndicator())),
      if(!loading && connections.isEmpty) const Text('Todavía no has conectado proveedores.'),
      for(final connection in connections) connectionCard(connection),
      if(activeConnectionId!=null) availableProjectsCard(),
    ]),
  );

  Widget connectionCard(Map<String,dynamic> connection) {
    final id=connection['id']?.toString() ?? '', providerId=connection['provider_id']?.toString() ?? '';
    final name=providers[providerId] ?? providerId, status=connection['status']?.toString() ?? 'unknown';
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Icon(Icons.cloud_done_outlined),const SizedBox(width:8),
        Expanded(child:Text(connection['label']?.toString() ?? name,style:const TextStyle(fontWeight:FontWeight.w600))),
        Chip(label:Text(status))]),
      Text(name,style:const TextStyle(color:Colors.white70)),
      if(connection['account_subject'] is String) Text('Cuenta: ${connection['account_subject']}',
        style:const TextStyle(fontSize:12,color:Colors.white60)),
      Text('Proyectos seleccionados: ${selectedFor(id).length}',style:const TextStyle(fontSize:12)),
      Align(alignment:Alignment.centerRight,child:TextButton.icon(
        onPressed:id.isEmpty?null:()=>showProjects(id),icon:const Icon(Icons.folder_open),label:const Text('Ver proyectos'))),
    ])));
  }

  Widget availableProjectsCard() {
    final selected=selectedFor(activeConnectionId!).map((p)=>p['external_project_id']?.toString()).toSet();
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Proyectos disponibles',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
      if(candidates.isEmpty) const Padding(padding:EdgeInsets.only(top:8),child:Text('No se encontraron proyectos para esta cuenta.')),
      for(final item in candidates)
        ListTile(contentPadding:EdgeInsets.zero,title:Text(item['display_name']?.toString() ?? 'Proyecto'),
          subtitle:Text(item['external_project_id']?.toString() ?? ''),
          trailing:selected.contains(item['external_project_id']?.toString())
            ? const Icon(Icons.check_circle,color:Colors.green)
            : IconButton(tooltip:'Seleccionar proyecto',
                icon:savingProjects.contains(item['external_project_id']?.toString())
                  ? const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2))
                  : const Icon(Icons.add_circle_outline),
                onPressed:savingProjects.contains(item['external_project_id']?.toString())?null:()=>selectProject(item))),
    ])));
  }
}
