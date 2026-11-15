import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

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
  String auth = 'api_key';
  bool loading = true, saving = false;
  String? error;
  List<Map<String,dynamic>> apis = [];
  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() {
    name.dispose(); endpoint.dispose(); secret.dispose(); header.dispose(); path.dispose();
    if(widget.client==null) client.close();
    super.dispose();
  }
  Future<String> token() async {
    if(widget.tokenProvider!=null) return widget.tokenProvider!();
    final user=FirebaseAuth.instance.currentUser;
    if(user==null || user.uid!=widget.uid) throw StateError('Inicia sesión.');
    final value=await user.getIdToken();
    if(value==null || value.isEmpty) throw StateError('Sesión no válida.');
    return value;
  }
  Future<Map<String,dynamic>> call(String route,{String method='GET',Map<String,dynamic>? body}) async {
    const hosts={'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev','ai-agent-ultimate.gonzalez24029.workers.dev'};
    if(baseUri.scheme!='https' || !hosts.contains(baseUri.host) || baseUri.port!=443 ||
       baseUri.userInfo.isNotEmpty || baseUri.hasQuery || baseUri.hasFragment) {
      throw StateError('Servidor de Sara no permitido.');
    }
    final headers={'accept':'application/json','authorization':'Bearer '+await token(),
      if(body!=null) 'content-type':'application/json'};
    final uri=baseUri.resolve(route);
    final response=method=='POST'
      ? await client.post(uri,headers:headers,body:jsonEncode(body)).timeout(const Duration(seconds:45))
      : method=='DELETE'
        ? await client.delete(uri,headers:headers).timeout(const Duration(seconds:30))
        : await client.get(uri,headers:headers).timeout(const Duration(seconds:30));
    final data=jsonDecode(response.body);
    if(data is! Map<String,dynamic>) throw StateError('Respuesta inválida.');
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
    } catch(e) {
      if(mounted) setState(() { loading=false; error=e.toString().replaceFirst('Bad state: ',''); });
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
  Future<void> test(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '', route=path.text.trim();
    if(id.isEmpty || route.isEmpty || route.startsWith('/') || route.contains('..')) {
      setState(() { error='Ruta relativa no válida.'; }); return;
    }
    try {
      final result=await call('/v1/integrations/api/'+id+'/execute',method:'POST',
        body:{'method':'GET','path':route});
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('Respuesta HTTP '+(result['status']?.toString() ?? '?'))));
    } catch(e) {
      if(mounted) setState(() { error=e.toString().replaceFirst('Bad state: ',''); });
    }
  }
  Future<void> remove(Map<String,dynamic> api) async {
    final id=api['id']?.toString() ?? '';
    final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Eliminar API'),
      content:Text('¿Eliminar '+(api['name']?.toString() ?? 'esta API')+' de tu cuenta?'),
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
          const Text('Agregar API personalizada',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
          TextField(controller:name,decoration:const InputDecoration(labelText:'Nombre')),
          TextField(controller:endpoint,keyboardType:TextInputType.url,
            decoration:const InputDecoration(labelText:'URL base HTTPS',hintText:'https://api.example.com/v1/')),
          DropdownButtonFormField<String>(value:auth,decoration:const InputDecoration(labelText:'Autenticación'),
            items:const [
              DropdownMenuItem(value:'none',child:Text('Sin autenticación')),
              DropdownMenuItem(value:'bearer',child:Text('Bearer Token')),
              DropdownMenuItem(value:'api_key',child:Text('API Key')),
            ],onChanged:saving?null:(v){if(v!=null)setState(() { auth=v; });}),
          if(auth=='api_key') TextField(controller:header,decoration:const InputDecoration(labelText:'Encabezado API Key')),
          if(auth!='none') TextField(controller:secret,obscureText:true,autocorrect:false,
            enableSuggestions:false,decoration:const InputDecoration(labelText:'Token / API Key')),
          const SizedBox(height:12),
          FilledButton.icon(onPressed:saving?null:add,icon:const Icon(Icons.add_link),
            label:Text(saving?'Guardando…':'Agregar API')),
          const Text('El host debe estar autorizado por el backend. Las llamadas de escritura requieren aprobación.',
            style:TextStyle(fontSize:12,color:Colors.white60)),
        ]))),
      if(error!=null) Card(color:Theme.of(context).colorScheme.errorContainer,
        child:Padding(padding:const EdgeInsets.all(12),child:Text(error!))),
      Row(children:[const Expanded(child:Text('Mis APIs',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600))),
        IconButton(onPressed:loading?null:load,icon:const Icon(Icons.refresh))]),
      if(loading) const Center(child:CircularProgressIndicator()),
      if(!loading && apis.isEmpty) const Text('Todavía no has agregado APIs.'),
      for(final api in apis) Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(api['name']?.toString() ?? 'API',style:const TextStyle(fontWeight:FontWeight.w600)),
          Text(api['base_url']?.toString() ?? '',style:const TextStyle(fontSize:12,color:Colors.white70)),
          TextField(controller:path,decoration:const InputDecoration(labelText:'Ruta de prueba GET',hintText:'health')),
          Row(children:[
            TextButton.icon(onPressed:()=>test(api),icon:const Icon(Icons.play_arrow),label:const Text('Probar lectura')),
            const Spacer(),
            IconButton(onPressed:()=>remove(api),icon:const Icon(Icons.delete_outline)),
          ]),
        ]))),
    ]));
}
