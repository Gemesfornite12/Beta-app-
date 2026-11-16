import 'dart:convert';
import 'dart:math' as math;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class SaraApiHubScreen extends StatefulWidget {
  const SaraApiHubScreen({super.key, required this.uid, this.baseUri, this.client, this.tokenProvider});
  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  static const apiBaseUrl = String.fromEnvironment('SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
  @override
  State<SaraApiHubScreen> createState() => _SaraApiHubScreenState();
}

class _SaraApiHubScreenState extends State<SaraApiHubScreen> {
  late final Uri baseUri = widget.baseUri ?? Uri.parse(SaraApiHubScreen.apiBaseUrl);
  late final http.Client client = widget.client ?? http.Client();
  final name = TextEditingController(), endpoint = TextEditingController();
  final secret = TextEditingController(), header = TextEditingController(text:'x-api-key');
  final path = TextEditingController(text:'health');
  final queryJson = TextEditingController(text:'{}'), headersJson = TextEditingController(text:'{}'), bodyJson = TextEditingController(text:'{}');
  String auth = 'api_key', method = 'GET';
  List<Map<String,dynamic>> history = [];
  final webhookName = TextEditingController();
  final webhookTarget = TextEditingController();
  final webhookPayload = TextEditingController(text:'{"test":true}');
  final webhookEvent = TextEditingController(text:'test.ping');
  final openApiUrl = TextEditingController();
  String webhookDirection = 'incoming';
  List<Map<String,dynamic>> webhooks = [];
  bool webhookLoading = false;
  bool openApiImporting = false;
  bool loading = true, saving = false, executing = false;
  String? error;
  List<Map<String,dynamic>> apis = [];
  final oauthAuthorizationUrl = TextEditingController();
  final oauthTokenUrl = TextEditingController();
  final oauthClientId = TextEditingController();
  final oauthClientSecret = TextEditingController();
  final oauthScopes = TextEditingController();
  final Map<String,Map<String,dynamic>> oauthStates = {};
  bool oauthBusy = false;
  String oauthProvider = 'custom';
  String oauthTokenAuthMethod = 'client_secret_post';
  String oauthTokenResponseFormat = 'auto';
  static const Map<String,Map<String,dynamic>> oauthPresets = {
    'github': {'authorization_url':'https://github.com/login/oauth/authorize','token_url':'https://github.com/login/oauth/access_token','auth':'client_secret_post','format':'json','scopes':'read:user, user:email, offline_access'},
    'gitlab': {'authorization_url':'https://gitlab.com/oauth/authorize','token_url':'https://gitlab.com/oauth/token','auth':'client_secret_post','format':'json','scopes':'read_user, read_api'},
    'cloudflare': {'authorization_url':'https://dash.cloudflare.com/oauth2/auth','token_url':'https://dash.cloudflare.com/oauth2/token','auth':'client_secret_basic','format':'json','scopes':''},
    'supabase': {'authorization_url':'https://api.supabase.com/v1/oauth/authorize','token_url':'https://api.supabase.com/v1/oauth/token','auth':'client_secret_basic','format':'json','scopes':''},
    'google': {'authorization_url':'https://accounts.google.com/o/oauth2/v2/auth','token_url':'https://oauth2.googleapis.com/token','auth':'client_secret_post','format':'json','scopes':'openid, email, profile'},
    'microsoft': {'authorization_url':'https://login.microsoftonline.com/common/oauth2/v2.0/authorize','token_url':'https://login.microsoftonline.com/common/oauth2/v2.0/token','auth':'client_secret_post','format':'json','scopes':'openid, profile, offline_access, User.Read'},
    'custom': {'authorization_url':'','token_url':'','auth':'client_secret_post','format':'auto','scopes':''},
  };
  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() {
    name.dispose(); endpoint.dispose(); secret.dispose(); header.dispose(); path.dispose(); queryJson.dispose(); headersJson.dispose(); bodyJson.dispose(); webhookName.dispose(); webhookTarget.dispose(); webhookPayload.dispose(); webhookEvent.dispose(); oauthAuthorizationUrl.dispose(); oauthTokenUrl.dispose(); oauthClientId.dispose(); oauthClientSecret.dispose(); oauthScopes.dispose(); openApiUrl.dispose();
    if(widget.client==null) client.close();
    super.dispose();
  }
  Future<String> token() async {
    if(widget.tokenProvider!=null) return widget.tokenProvider!();
    final user=FirebaseAuth.instance.currentUser;
    if(user==null || user.uid!=widget.uid) throw StateError('Inicia sesiÃÂÃÂÃÂÃÂ³n.');
    final value=await user.getIdToken();
    if(value==null || value.isEmpty) throw StateError('SesiÃÂÃÂÃÂÃÂ³n no vÃÂÃÂÃÂÃÂ¡lida.');
    return value;
  }
  Future<Map<String,dynamic>> call(String route,{String method='GET',Map<String,dynamic>? body,Map<String,String> extraHeaders=const {}}) async {
    const hosts={'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev','ai-agent-ultimate.gonzalez24029.workers.dev'};
    if(baseUri.scheme!='https' || !hosts.contains(baseUri.host) || baseUri.port!=443 ||
       baseUri.userInfo.isNotEmpty || baseUri.hasQuery || baseUri.hasFragment) {
      throw StateError('Servidor de Sara no permitido.');
    }
    final headers=<String,String>{'accept':'application/json','authorization':'Bearer '+await token(),
      ...extraHeaders,if(body!=null) 'content-type':'application/json'};
    final request=http.Request(method,baseUri.resolve(route))..headers.addAll(headers);
    if(body!=null) request.body=jsonEncode(body);
    final streamed=await client.send(request).timeout(const Duration(seconds:45));
    final response=await http.Response.fromStream(streamed);
    final data=jsonDecode(response.body);
    if(data is! Map<String,dynamic>) throw StateError('Respuesta invÃÂÃÂÃÂÃÂ¡lida.');
    if(response.statusCode<200 || response.statusCode>=300) {
      throw StateError(data['error']?.toString() ?? 'request_failed');
    }
    return data;
  }
  List<Map<String,dynamic>> parse(dynamic value)=>value is List
    ? value.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList()
    : <Map<String,dynamic>>[];
  Future<void> load() async {
    if(mounted) setState(() { loading=true; error=null; });
    try {
      final result=await call('/v1/integrations/api');
      if(mounted) setState(() { apis=parse(result['integrations']); loading=false; });
      await loadWebhooks();
    } catch(e) {
      if(mounted) setState(() { loading=false; error=e.toString().replaceFirst('Bad state: ',''); });
    }
  }
  Future<void> openOfficialApiDirectory() async {
    final uri=Uri.parse('https://hub.openapihub.com/');
    try {
      final opened=await launchUrl(uri,mode:LaunchMode.externalApplication);
      if(!opened && mounted) setState(()=>error='No se pudo abrir OpenAPIHub.');
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    }
  }
  Future<void> importOpenApi() async {
    final source=openApiUrl.text.trim();
    if(source.isEmpty || openApiImporting) {
      if(source.isEmpty) setState(()=>error='Introduce la URL directa del archivo OpenAPI JSON.');
      return;
    }
    setState(()=>openApiImporting=true);
    try {
      final result=await call('/v1/integrations/api/openapi/import',method:'POST',body:{'spec_url':source});
      openApiUrl.clear();
      await load();
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:Text('Importada: '+(result['title']?.toString() ?? 'API')+' · '+(result['operation_count']?.toString() ?? '0')+' operaciones. Configura autenticación antes de usar endpoints protegidos.'),
      ));
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    } finally {
      if(mounted) setState(()=>openApiImporting=false);
    }
  }
  Future<void> add() async {
    if(name.text.trim().isEmpty || endpoint.text.trim().isEmpty ||
       (auth!='none' && secret.text.trim().isEmpty) || saving) {
      setState(() { error='Completa nombre, URL y credencial requerida.'; }); return;
    }
    setState(() { saving=true; error=null; });
    try {
      await call('/v1/integrations/api',method:'POST',body:{
        'name':name.text.trim(),'base_url':endpoint.text.trim(),'auth_type':auth,
        if(auth!='none') 'secret':secret.text,
        if(auth=='api_key') 'auth_header':header.text.trim().isEmpty?'x-api-key':header.text.trim(),
      });
      name.clear(); endpoint.clear(); secret.clear(); await load();
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('API agregada.')));
    } catch(e) {
      secret.clear();
      if(mounted) setState(() { error=e.toString().replaceFirst('Bad state: ',''); });
    } finally { if(mounted) setState(() { saving=false; }); }
  }
  Future<void> showOpenApiOperations(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    if(id.isEmpty) return;
    try {
      final result=await call('/v1/integrations/api/'+id+'/openapi');
      final operations=parse(result['operations']);
      if(!mounted) return;
      await showDialog<void>(context:context,builder:(dialogContext)=>AlertDialog(
        title:Text(result['title']?.toString() ?? 'Operaciones OpenAPI'),
        content:SizedBox(width:420,height:420,child:operations.isEmpty
          ? const Center(child:Text('No hay operaciones disponibles.'))
          : ListView.builder(itemCount:operations.length,itemBuilder:(context,index){
              final operation=operations[index];
              final operationMethod=operation['method']?.toString() ?? 'GET';
              final operationPath=operation['path']?.toString() ?? '';
              final summary=operation['summary']?.toString() ?? '';
              return ListTile(
                dense:true,
                title:Text(operationMethod+' '+operationPath,style:const TextStyle(fontSize:12)),
                subtitle:summary.isEmpty?null:Text(summary,maxLines:2,overflow:TextOverflow.ellipsis),
                onTap:(){
                  setState(() {
                    method=operationMethod;
                    path.text=operationPath.replaceFirst(RegExp(r'^/'), '');
                  });
                  Navigator.of(dialogContext).pop();
                },
              );
            })),
        actions:[TextButton(onPressed:()=>Navigator.of(dialogContext).pop(),child:const Text('Cerrar'))],
      ));
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    }
  }
  Future<void> test(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '', route=path.text.trim();
    if(id.isEmpty || route.isEmpty || route.startsWith('/') || route.contains('..')) {
      setState(() { error='Ruta relativa no vÃÂÃÂÃÂÃÂ¡lida.'; }); return;
    }
    if(executing) return;
    setState(()=>executing=true);
    try {
      final query=jsonDecode(queryJson.text.isEmpty?'{}':queryJson.text);
      final customHeaders=jsonDecode(headersJson.text.isEmpty?'{}':headersJson.text);
      final requestBody=jsonDecode(bodyJson.text.isEmpty?'{}':bodyJson.text);
      if(query is! Map || customHeaders is! Map || requestBody is! Map) {
        throw const FormatException('ParÃÂÃÂÃÂÃÂ¡metros, headers y cuerpo deben ser objetos JSON.');
      }
      final operation=<String,dynamic>{
        'method':method,'path':route,
        if(query.isNotEmpty) 'query':query,
        if(customHeaders.isNotEmpty) 'headers':customHeaders,
        if(method!='GET' && method!='HEAD' && requestBody.isNotEmpty) 'body':requestBody,
      };
      String? approvalId;
      if(['POST','PUT','PATCH','DELETE'].contains(method)) {
        final approval=await call('/v1/integrations/api/'+id+'/approvals',method:'POST',body:operation);
        approvalId=approval['approval_id']?.toString();
        if(approvalId==null || approvalId.isEmpty) throw StateError('No se recibiÃÂÃÂÃÂÃÂ³ aprobaciÃÂÃÂÃÂÃÂ³n.');
        final accepted=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
          title:const Text('Confirmar operaciÃÂÃÂÃÂÃÂ³n'),
          content:Text('Vas a ejecutar '+method+' en '+(api['name']?.toString() ?? 'tu API')+' en la ruta '+route+'. Puede modificar o eliminar datos externos.'),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
            FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirmar')),
          ]));
        if(accepted!=true) return;
        await call('/v1/integrations/api/'+id+'/approvals/'+approvalId+'/confirm',method:'POST',body:{});
      }
      final idem='api-hub-'+DateTime.now().microsecondsSinceEpoch.toString()+'-'+widget.uid.hashCode.abs().toString();
      final result=await call('/v1/integrations/api/'+id+'/execute',method:'POST',
        body:{...operation,if(approvalId!=null) 'approval_id':approvalId},
        extraHeaders:{if(approvalId!=null) 'idempotency-key':idem});
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('Respuesta HTTP '+(result['status']?.toString() ?? '?'))));
      await loadHistory(api);
    } catch(e) {
      if(mounted) setState(() { error=e.toString().replaceFirst('Bad state: ',''); });
    } finally {
      if(mounted) setState(()=>executing=false);
    }
  }
  Future<void> loadHistory(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    if(id.isEmpty) return;
    try {
      final result=await call('/v1/integrations/api/'+id+'/history');
      if(mounted) setState(() { history=parse(result['history']); });
    } catch(e) {
      if(mounted) setState(() { error=e.toString().replaceFirst('Bad state: ',''); });
    }
  }
  Future<void> rotateCredential(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    if(id.isEmpty) return;
    final secretController=TextEditingController();
    final headerController=TextEditingController(text:'x-api-key');
    var nextAuth='bearer';
    try {
      final accepted=await showDialog<bool>(context:context,builder:(context)=>StatefulBuilder(
        builder:(context,setDialogState)=>AlertDialog(
          title:const Text('Actualizar credencial'),
          content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            const Text('La credencial nueva sustituirÃÂÃÂÃÂÃÂ¡ la anterior. Nunca se mostrarÃÂÃÂÃÂÃÂ¡ la credencial guardada.'),
            DropdownButtonFormField<String>(value:nextAuth,decoration:const InputDecoration(labelText:'Tipo de autenticaciÃÂÃÂÃÂÃÂ³n'),
              items:const [
                DropdownMenuItem(value:'none',child:Text('Sin autenticaciÃÂÃÂÃÂÃÂ³n')),
                DropdownMenuItem(value:'bearer',child:Text('Bearer Token')),
                DropdownMenuItem(value:'api_key',child:Text('API Key')),
              ],onChanged:(v){if(v!=null)setDialogState(()=>nextAuth=v);}),
            if(nextAuth=='api_key') TextField(controller:headerController,decoration:const InputDecoration(labelText:'Header de API Key')),
            if(nextAuth!='none') TextField(controller:secretController,obscureText:true,autocorrect:false,
              enableSuggestions:false,decoration:const InputDecoration(labelText:'Nueva credencial')),
          ])),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
            FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Guardar')),
          ],
        )));
      if(accepted!=true) return;
      if(nextAuth!='none' && secretController.text.trim().isEmpty) {
        if(mounted) setState(()=>error='Introduce la nueva credencial.');
        return;
      }
      await call('/v1/integrations/api/'+id+'/credentials',method:'PUT',body:{
        'auth_type':nextAuth,
        if(nextAuth!='none') 'secret':secretController.text,
        if(nextAuth=='api_key') 'auth_header':headerController.text.trim().isEmpty?'x-api-key':headerController.text.trim(),
      });
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Credencial actualizada y cifrada en el backend.')));
      await load();
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    } finally {
      secretController.clear();
      secretController.dispose();
      headerController.dispose();
    }
  }

  String newWebhookSecret() {
    final random=math.Random.secure();
    final bytes=List<int>.generate(48, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
  Future<void> loadWebhooks() async {
    if(mounted) setState(()=>webhookLoading=true);
    try {
      final result=await call('/v1/integrations/api/webhooks');
      if(mounted) setState(()=>webhooks=parse(result['webhooks']));
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    } finally {
      if(mounted) setState(()=>webhookLoading=false);
    }
  }
  Future<void> addWebhook() async {
    final label=webhookName.text.trim();
    final target=webhookTarget.text.trim();
    if(label.isEmpty || (webhookDirection=='outgoing' && target.isEmpty)) {
      setState(()=>error='Completa el nombre y la URL destino para webhooks salientes.'); return;
    }
    final signingSecret=newWebhookSecret();
    try {
      final result=await call('/v1/integrations/api/webhooks',method:'POST',body:{
        'name':label,'direction':webhookDirection,'secret':signingSecret,
        if(webhookDirection=='outgoing') 'target_url':target,
      });
      webhookName.clear(); webhookTarget.clear();
      await loadWebhooks();
      if(!mounted) return;
      final incomingUrl=result['incoming_url']?.toString();
      await showDialog<void>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Webhook creado'),
        content:SingleChildScrollView(child:SelectableText([
          if(incomingUrl!=null) 'URL de recepciÃÂÃÂÃÂÃÂ³n:\n'+incomingUrl,
          'Secreto de firma (se muestra una sola vez):\n'+signingSecret,
          'Guarda estos datos en un lugar seguro. Sara no volverÃÂÃÂÃÂÃÂ¡ a mostrar el secreto.',
        ].join('\n\n'))),
        actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Entendido'))],
      ));
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    }
  }
  Future<void> dispatchWebhook(Map<String,dynamic> hook) async {
    final id=hook['id']?.toString() ?? '';
    if(id.isEmpty) return;
    final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Enviar evento externo'),
      content:Text('Sara enviarÃÂÃÂÃÂÃÂ¡ el evento "'+webhookEvent.text.trim()+'" al destino configurado.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Enviar')),
      ]));
    if(confirmed!=true) return;
    try {
      final payload=jsonDecode(webhookPayload.text.isEmpty?'{}':webhookPayload.text);
      if(payload is! Map) throw const FormatException('El payload debe ser un objeto JSON.');
      final result=await call('/v1/integrations/api/webhooks/'+id+'/dispatch',method:'POST',
        body:{'event_type':webhookEvent.text.trim(),'payload':payload});
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:Text(result['delivered']==true?'Webhook enviado.':'Entrega: '+(result['status']?.toString() ?? 'desconocida'))));
      await loadWebhooks();
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    }
  }
  Future<void> showWebhookHistory(Map<String,dynamic> hook) async {
    final id=hook['id']?.toString() ?? '';
    if(id.isEmpty) return;
    try {
      final direction=hook['direction']=='incoming'?'events':'deliveries';
      final result=await call('/v1/integrations/api/webhooks/'+id+'/'+direction);
      final entries=parse(result[direction]);
      if(!mounted) return;
      await showDialog<void>(context:context,builder:(context)=>AlertDialog(
        title:Text('Historial ÃÂÃÂÃÂÃÂ· '+(hook['name']?.toString() ?? 'Webhook')),
        content:SizedBox(width:420,child:entries.isEmpty
          ? const Text('TodavÃÂÃÂÃÂÃÂ­a no hay eventos.')
          : ListView(shrinkWrap:true,children:entries.take(20).map((entry)=>ListTile(
              dense:true,
              title:Text(entry['event_type']?.toString() ?? entry['event_id']?.toString() ?? 'Evento'),
              subtitle:Text(entry['created_at']?.toString() ?? entry['received_at']?.toString() ?? ''),
            )).toList())),
        actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cerrar'))],
      ));
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    }
  }
  Future<void> removeWebhook(Map<String,dynamic> hook) async {
    final id=hook['id']?.toString() ?? '';
    if(id.isEmpty) return;
    final accepted=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Desactivar webhook'),
      content:Text('ÃÂÃÂÃÂÃÂ¿Desactivar '+(hook['name']?.toString() ?? 'este webhook')+'?'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Desactivar')),
      ]));
    if(accepted!=true) return;
    try { await call('/v1/integrations/api/webhooks/'+id,method:'DELETE'); await loadWebhooks(); }
    catch(e) { if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ','')); }
  }


  void applyOAuthPreset(String provider) {
    final preset=oauthPresets[provider] ?? oauthPresets['custom']!;
    setState(() {
      oauthProvider=provider;
      oauthAuthorizationUrl.text=preset['authorization_url'] as String;
      oauthTokenUrl.text=preset['token_url'] as String;
      oauthTokenAuthMethod=preset['auth'] as String;
      oauthTokenResponseFormat=preset['format'] as String;
      oauthScopes.text=preset['scopes'] as String;
      oauthClientSecret.clear();
    });
  }
  Future<void> loadOAuth(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    if(id.isEmpty) return;
    try {
      final config=await call('/v1/integrations/api/'+id+'/oauth2/config');
      final status=await call('/v1/integrations/api/'+id+'/oauth2/status');
      if(!mounted) return;
      oauthProvider=config['provider']?.toString() ?? 'custom';
      oauthTokenAuthMethod=config['token_auth_method']?.toString() ?? 'client_secret_post';
      oauthTokenResponseFormat=config['token_response_format']?.toString() ?? 'auto';
      oauthAuthorizationUrl.text=config['authorization_url']?.toString() ?? '';
      oauthTokenUrl.text=config['token_url']?.toString() ?? '';
      oauthClientId.text=config['client_id']?.toString() ?? '';
      oauthScopes.text=(config['scopes'] is List ? (config['scopes'] as List).join(', ') : '');
      oauthClientSecret.clear();
      setState(()=>oauthStates[id]={...config,...status});
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    }
  }
  Future<void> saveOAuth(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    if(id.isEmpty || oauthBusy) return;
    final scopes=oauthScopes.text.split(',').map((s)=>s.trim()).where((s)=>s.isNotEmpty).toList();
    if(oauthAuthorizationUrl.text.trim().isEmpty || oauthTokenUrl.text.trim().isEmpty ||
       oauthClientId.text.trim().isEmpty || (oauthTokenAuthMethod!='none' && oauthClientSecret.text.isEmpty)) {
      setState(()=>error='Completa las URLs OAuth, Client ID y Client Secret.');
      return;
    }
    setState(()=>oauthBusy=true);
    try {
      await call('/v1/integrations/api/'+id+'/oauth2/config',method:'PUT',body:{
        'provider':oauthProvider,
        'token_auth_method':oauthTokenAuthMethod,
        'token_response_format':oauthTokenResponseFormat,
        'authorization_url':oauthAuthorizationUrl.text.trim(),
        'token_url':oauthTokenUrl.text.trim(),
        'client_id':oauthClientId.text.trim(),
        if(oauthTokenAuthMethod!='none') 'client_secret':oauthClientSecret.text,
        'scopes':scopes,
      });
      oauthClientSecret.clear();
      await loadOAuth(api);
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ConfiguraciÃÂÃÂ³n OAuth guardada.')));
    } catch(e) {
      oauthClientSecret.clear();
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    } finally { if(mounted) setState(()=>oauthBusy=false); }
  }
  Future<void> connectOAuth(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    if(id.isEmpty || oauthBusy) return;
    setState(()=>oauthBusy=true);
    try {
      final result=await call('/v1/integrations/api/'+id+'/oauth2/connect',method:'POST',body:{});
      final uri=Uri.tryParse(result['authorization_url']?.toString() ?? '');
      if(uri==null || uri.scheme!='https' || !await launchUrl(uri,mode:LaunchMode.externalApplication)) {
        throw StateError('No se pudo abrir la pÃÂÃÂ¡gina de autorizaciÃÂÃÂ³n.');
      }
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Autoriza el acceso en el proveedor y vuelve a OmniStudio.')));
    } catch(e) {
      if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ',''));
    } finally { if(mounted) setState(()=>oauthBusy=false); }
  }
  Future<void> disconnectOAuth(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    if(id.isEmpty) return;
    final accepted=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Desconectar OAuth'),
      content:const Text('Se eliminarÃÂÃÂ¡n los tokens guardados para esta API.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Desconectar')),
      ]));
    if(accepted!=true) return;
    try { await call('/v1/integrations/api/'+id+'/oauth2/status',method:'DELETE'); await loadOAuth(api); }
    catch(e) { if(mounted) setState(()=>error=e.toString().replaceFirst('Bad state: ','')); }
  }

  Future<void> remove(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Eliminar API'),
      content:Text('ÃÂÃÂÃÂÃÂ¿Eliminar '+(api['name']?.toString() ?? 'esta API')+' de tu cuenta?'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Eliminar')),
      ]));
    if(yes!=true || id.isEmpty) return;
    try { await call('/v1/integrations/api/'+id,method:'DELETE'); await load(); }
    catch(e) { if(mounted) setState(() { error=e.toString().replaceFirst('Bad state: ',''); }); }
  }
  @override
  Widget build(BuildContext context)=>RefreshIndicator(onRefresh:load,child:ListView(
    padding:const EdgeInsets.all(16),children:[
      const Text('API Hub',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700)),
      const SizedBox(height:8),
      const Text('Agrega APIs HTTPS. Las credenciales se cifran en el backend y quedan aisladas por cuenta.',
        style:TextStyle(color:Colors.white70)),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Gestor central de autenticación',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
          Text('${apis.length} conexiones · credenciales protegidas por cuenta'),
          const SizedBox(height:8),
          if(apis.isEmpty) const Text('Agrega una API para administrar aquí su método de autenticación.'),
          for(final api in apis) ListTile(
            contentPadding:EdgeInsets.zero,
            leading:Icon(api['oauth_configured']==true ? Icons.vpn_key : Icons.key_outlined),
            title:Text(api['name']?.toString() ?? 'API'),
            subtitle:Text(api['oauth_configured']==true
              ? (api['oauth_connected']==true ? 'OAuth 2.0 · Conectada' : 'OAuth 2.0 · Configurada, falta autorizar')
              : (api['auth_type']=='bearer' ? 'Bearer Token'
                : api['auth_type']=='api_key' ? 'API Key · '+(api['auth_header']?.toString() ?? 'x-api-key')
                : 'Sin autenticación')),
            trailing:Icon(api['oauth_configured']==true && api['oauth_connected']==true
              ? Icons.verified_outlined : Icons.settings_outlined),
          ),
          const Text('Los ajustes y permisos se administran en la tarjeta de cada API. OAuth y API Key/Bearer son métodos alternativos: no se enviarán dos credenciales a la vez.',
            style:TextStyle(fontSize:12,color:Colors.white60)),
        ]))),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Descubrir e importar APIs',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
          const Text('Busca APIs en el directorio oficial y pega la URL directa de una especificación OpenAPI JSON. El host del archivo y el servidor API deben estar aprobados por seguridad.'),
          const SizedBox(height:8),
          OutlinedButton.icon(onPressed:openOfficialApiDirectory,icon:const Icon(Icons.travel_explore),
            label:const Text('Descubrir APIs en OpenAPIHub')),
          TextField(controller:openApiUrl,keyboardType:TextInputType.url,
            decoration:const InputDecoration(labelText:'URL directa OpenAPI JSON',hintText:'https://api.example.com/openapi.json')),
          const SizedBox(height:8),
          FilledButton.icon(onPressed:openApiImporting?null:importOpenApi,
            icon:const Icon(Icons.file_download_outlined),
            label:Text(openApiImporting?'Importando…':'Importar especificación')),
          const Text('Se admiten OpenAPI 3.x JSON y Swagger 2.0 JSON. La importación no conecta cuentas ni ejecuta operaciones.',style:TextStyle(fontSize:12,color:Colors.white60)),
        ]))),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Agregar API personalizada',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
          TextField(controller:name,decoration:const InputDecoration(labelText:'Nombre')),
          TextField(controller:endpoint,keyboardType:TextInputType.url,
            decoration:const InputDecoration(labelText:'URL base HTTPS',hintText:'https://api.example.com/v1/')),
          DropdownButtonFormField<String>(value:auth,decoration:const InputDecoration(labelText:'AutenticaciÃÂÃÂÃÂÃÂ³n'),
            items:const [
              DropdownMenuItem(value:'none',child:Text('Sin autenticaciÃÂÃÂÃÂÃÂ³n')),
              DropdownMenuItem(value:'bearer',child:Text('Bearer Token')),
              DropdownMenuItem(value:'api_key',child:Text('API Key')),
            ],onChanged:saving?null:(v){if(v!=null)setState(() { auth=v; });}),
          if(auth=='api_key') TextField(controller:header,decoration:const InputDecoration(labelText:'Encabezado API Key')),
          if(auth!='none') TextField(controller:secret,obscureText:true,autocorrect:false,
            enableSuggestions:false,decoration:const InputDecoration(labelText:'Token / API Key')),
          const SizedBox(height:12),
          FilledButton.icon(onPressed:saving?null:add,icon:const Icon(Icons.add_link),
            label:Text(saving?'GuardandoÃÂÃÂ¢ÃÂÃÂÃÂÃÂ¦':'Agregar API')),
          const Text('El host debe estar autorizado por el backend. Las llamadas de escritura requieren aprobaciÃÂÃÂÃÂÃÂ³n.',
            style:TextStyle(fontSize:12,color:Colors.white60)),
        ]))),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Webhooks',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
          const Text('Recibe eventos de otros servicios o envÃÂÃÂÃÂÃÂ­a eventos desde Sara a destinos HTTPS aprobados.'),
          TextField(controller:webhookName,decoration:const InputDecoration(labelText:'Nombre del webhook')),
          DropdownButtonFormField<String>(value:webhookDirection,decoration:const InputDecoration(labelText:'DirecciÃÂÃÂÃÂÃÂ³n'),
            items:const [
              DropdownMenuItem(value:'incoming',child:Text('Entrante ÃÂÃÂÃÂÃÂ· servicio ÃÂÃÂ¢ÃÂÃÂÃÂÃÂ Sara')),
              DropdownMenuItem(value:'outgoing',child:Text('Saliente ÃÂÃÂÃÂÃÂ· Sara ÃÂÃÂ¢ÃÂÃÂÃÂÃÂ servicio')),
            ],onChanged:(v){if(v!=null)setState(()=>webhookDirection=v);}),
          if(webhookDirection=='outgoing') TextField(controller:webhookTarget,keyboardType:TextInputType.url,
            decoration:const InputDecoration(labelText:'URL destino HTTPS')),
          const SizedBox(height:8),
          FilledButton.icon(onPressed:addWebhook,icon:const Icon(Icons.add),label:const Text('Crear webhook')),
          Row(children:[const Expanded(child:Text('Webhooks configurados')),IconButton(onPressed:loadWebhooks,icon:const Icon(Icons.refresh))]),
          if(webhookLoading) const LinearProgressIndicator(),
          if(!webhookLoading && webhooks.isEmpty) const Text('No hay webhooks configurados.'),
          for(final hook in webhooks) ListTile(
            contentPadding:EdgeInsets.zero,
            title:Text(hook['name']?.toString() ?? 'Webhook'),
            subtitle:Text((hook['direction']=='incoming'?'Entrante':'Saliente')+' ÃÂÃÂÃÂÃÂ· '+(hook['target_url']?.toString() ?? 'URL de recepciÃÂÃÂÃÂÃÂ³n protegida')),
            trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              IconButton(tooltip:'Ver historial',onPressed:()=>showWebhookHistory(hook),icon:const Icon(Icons.history)),
              if(hook['direction']=='outgoing') IconButton(tooltip:'Enviar evento de prueba',onPressed:()=>dispatchWebhook(hook),icon:const Icon(Icons.send)),
              IconButton(tooltip:'Desactivar',onPressed:()=>removeWebhook(hook),icon:const Icon(Icons.delete_outline)),
            ]),
          ),
          if(webhooks.any((h)=>h['direction']=='outgoing')) ...[
            TextField(controller:webhookEvent,decoration:const InputDecoration(labelText:'Tipo de evento para prueba')),
            TextField(controller:webhookPayload,decoration:const InputDecoration(labelText:'Payload JSON'),maxLines:2),
          ],
        ]))),
      if(error!=null) Card(color:Theme.of(context).colorScheme.errorContainer,
        child:Padding(padding:const EdgeInsets.all(12),child:Text(error!))),
      Row(children:[const Expanded(child:Text('Mis APIs',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600))),
        IconButton(onPressed:loading?null:load,icon:const Icon(Icons.refresh))]),
      if(loading) const Center(child:CircularProgressIndicator()),
      if(!loading && apis.isEmpty) const Text('TodavÃÂÃÂÃÂÃÂ­a no has agregado APIs.'),
      for(final api in apis) Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(api['name']?.toString() ?? 'API',style:const TextStyle(fontWeight:FontWeight.w600)),
          Text(api['base_url']?.toString() ?? '',style:const TextStyle(fontSize:12,color:Colors.white70)),
          if(api['openapi_title']!=null)
            Text('OpenAPI · '+api['openapi_title'].toString()+' · '+(api['openapi_operation_count']?.toString() ?? '0')+' operaciones',
              style:const TextStyle(fontSize:12,color:Colors.lightBlueAccent)),
          if(api['openapi_title']!=null)
            TextButton.icon(onPressed:()=>showOpenApiOperations(api),
              icon:const Icon(Icons.list_alt),label:const Text('Ver operaciones importadas')),
          DropdownButtonFormField<String>(value:method,decoration:const InputDecoration(labelText:'MÃÂÃÂÃÂÃÂ©todo HTTP'),
            items:const ['GET','HEAD','POST','PUT','PATCH','DELETE'].map((m)=>DropdownMenuItem(value:m,child:Text(m))).toList(),
            onChanged:executing?null:(v){if(v!=null)setState(() { method=v; });}),
          TextField(controller:path,decoration:const InputDecoration(labelText:'Ruta relativa',hintText:'health')),
          TextField(controller:queryJson,decoration:const InputDecoration(labelText:'ParÃÂÃÂÃÂÃÂ¡metros JSON',hintText:'{"page":1}'),maxLines:2),
          TextField(controller:headersJson,decoration:const InputDecoration(labelText:'Headers personalizados JSON',hintText:'{"x-client":"mobile"}'),maxLines:2),
          if(method!='GET' && method!='HEAD') TextField(controller:bodyJson,decoration:const InputDecoration(labelText:'Cuerpo JSON',hintText:'{"name":"ejemplo"}'),maxLines:3),
          ExpansionTile(
            tilePadding:EdgeInsets.zero,
            title:const Text('OAuth 2.0 ÃÂÃÂ· Authorization Code + PKCE'),
            subtitle:Text(oauthStates[api['id']?.toString()]?['connected']==true?'Conectada':'Configurar o revisar conexiÃÂÃÂ³n'),
            onExpansionChanged:(open){if(open) loadOAuth(api);},
            children:[
              DropdownButtonFormField<String>(
                value:oauthProvider,
                decoration:const InputDecoration(labelText:'Proveedor OAuth'),
                items:const [
                  DropdownMenuItem(value:'github',child:Text('GitHub')),
                  DropdownMenuItem(value:'gitlab',child:Text('GitLab.com')),
                  DropdownMenuItem(value:'cloudflare',child:Text('Cloudflare')),
                  DropdownMenuItem(value:'supabase',child:Text('Supabase Management API')),
                  DropdownMenuItem(value:'google',child:Text('Google')),
                  DropdownMenuItem(value:'microsoft',child:Text('Microsoft')),
                  DropdownMenuItem(value:'custom',child:Text('API personalizada')),
                ],
                onChanged:(value){if(value!=null) applyOAuthPreset(value);},
              ),
              DropdownButtonFormField<String>(
                value:oauthTokenAuthMethod,
                decoration:const InputDecoration(labelText:'Autenticacion del token endpoint'),
                items:const [
                  DropdownMenuItem(value:'client_secret_basic',child:Text('Client Secret Basic')),
                  DropdownMenuItem(value:'client_secret_post',child:Text('Client Secret Post')),
                  DropdownMenuItem(value:'none',child:Text('Public client + PKCE (sin secret)')),
                ],
                onChanged:(value){if(value!=null) setState(()=>oauthTokenAuthMethod=value);},
              ),
              DropdownButtonFormField<String>(
                value:oauthTokenResponseFormat,
                decoration:const InputDecoration(labelText:'Formato de respuesta del token'),
                items:const [
                  DropdownMenuItem(value:'auto',child:Text('Automatico')),
                  DropdownMenuItem(value:'json',child:Text('JSON')),
                  DropdownMenuItem(value:'form',child:Text('Form URL encoded')),
                ],
                onChanged:(value){if(value!=null) setState(()=>oauthTokenResponseFormat=value);},
              ),
              TextField(controller:oauthAuthorizationUrl,decoration:const InputDecoration(labelText:'Authorization URL HTTPS')),

              TextField(controller:oauthTokenUrl,decoration:const InputDecoration(labelText:'Token URL HTTPS')),
              TextField(controller:oauthClientId,decoration:const InputDecoration(labelText:'Client ID')),
              TextField(controller:oauthClientSecret,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:InputDecoration(labelText:oauthTokenAuthMethod=='none'?'Client Secret (no requerido)':'Client Secret')),
              TextField(controller:oauthScopes,decoration:const InputDecoration(labelText:'Scopes separados por coma')),
              const SizedBox(height:6),
              SelectableText('Callback URI: '+baseUri.resolve('/v1/integrations/api/oauth2/callback').toString(),style:const TextStyle(fontSize:11)),
              Wrap(spacing:8,children:[
                OutlinedButton(onPressed:oauthBusy?null:()=>saveOAuth(api),child:const Text('Guardar OAuth')),
                FilledButton(onPressed:oauthBusy?null:()=>connectOAuth(api),child:const Text('Conectar cuenta')),
                TextButton(onPressed:()=>loadOAuth(api),child:const Text('Actualizar estado')),
                if(oauthStates[api['id']?.toString()]?['connected']==true)
                  TextButton(onPressed:()=>disconnectOAuth(api),child:const Text('Desconectar')),
              ]),
              const SizedBox(height:8),
            ],
          ),
          Row(children:[
            TextButton.icon(onPressed:()=>test(api),icon:const Icon(Icons.play_arrow),label:Text('Ejecutar '+method)),
            TextButton.icon(onPressed:()=>loadHistory(api),icon:const Icon(Icons.history),label:const Text('Historial')),
            TextButton.icon(onPressed:()=>rotateCredential(api),icon:const Icon(Icons.key),label:const Text('Credencial')),
            const Spacer(),
            IconButton(onPressed:()=>remove(api),icon:const Icon(Icons.delete_outline)),
          ]),
          for(final item in history.take(5)) ListTile(dense:true,contentPadding:EdgeInsets.zero,
            title:Text((item['method']?.toString() ?? '')+' ÃÂÃÂÃÂÃÂ· '+(item['outcome']?.toString() ?? '')),
            subtitle:Text((item['request_path']?.toString() ?? '')+' ÃÂÃÂÃÂÃÂ· HTTP '+(item['http_status']?.toString() ?? 'ÃÂÃÂ¢ÃÂÃÂÃÂÃÂ'))),
        ]))),
    ]));
}
