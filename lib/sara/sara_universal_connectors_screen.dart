import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// UI for Sara's SOAP, JSON-RPC, XML-RPC and OpenAPI protocol routes.
class SaraUniversalConnectorsScreen extends StatefulWidget {
  const SaraUniversalConnectorsScreen({super.key});

  @override
  State<SaraUniversalConnectorsScreen> createState() => _SaraUniversalConnectorsScreenState();
}

class _SaraUniversalConnectorsScreenState extends State<SaraUniversalConnectorsScreen> {
  static final Uri _base = Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
  final _client = http.Client();
  final _label = TextEditingController();
  final _url = TextEditingController();
  final _secret = TextEditingController();
  final _header = TextEditingController(text: 'x-api-key');
  final _document = TextEditingController();
  String _protocol = 'openapi';
  String _auth = 'none';
  bool _allowWrite = false;
  bool _busy = false;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() {
    _client.close(); _label.dispose(); _url.dispose(); _secret.dispose();
    _header.dispose(); _document.dispose(); super.dispose();
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión en Sara para usar conectores.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw StateError('No se pudo validar tu sesión.');
    final headers = <String, String>{'accept':'application/json','authorization':'Bearer $token',if(body != null)'content-type':'application/json'};
    final uri = _base.resolve(path);
    final response = method == 'POST'
      ? await _client.post(uri, headers: headers, body: jsonEncode(body))
      : method == 'DELETE' ? await _client.delete(uri, headers: headers) : await _client.get(uri, headers: headers);
    dynamic data;
    try { data = jsonDecode(response.body); } catch (_) { throw StateError('Respuesta no válida del servidor.'); }
    if (data is! Map<String, dynamic>) throw StateError('Respuesta no válida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError((data['error'] is String ? data['error'] : 'request_failed').toString() + ' (' + response.statusCode.toString() + ')');
    }
    return data;
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/integrations/protocols');
      final rows = data['connectors'];
      final parsed = rows is List ? rows.whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList() : <Map<String,dynamic>>[];
      if (mounted) setState(() { _items = parsed; _loading = false; });
    } catch (e) { if (mounted) setState(() { _loading = false; _error = e.toString(); }); }
  }

  Future<void> _create() async {
    final label = _label.text.trim();
    final uri = Uri.tryParse(_url.text.trim());
    if (label.isEmpty || uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      setState(() => _error = 'Completa el nombre y una URL HTTPS válida.'); return;
    }
    if (_auth != 'none' && _secret.text.isEmpty) { setState(() => _error = 'Completa la credencial de la API.'); return; }
    final auth = <String,dynamic>{'type':'none'};
    if (_auth == 'bearer') { auth..clear()..addAll({'type':'bearer','token':_secret.text}); }
    if (_auth == 'api_key') {
      if (!RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(_header.text.trim())) { setState(() => _error = 'Nombre de encabezado API Key inválido.'); return; }
      auth..clear()..addAll({'type':'api_key','token':_secret.text,'header_name':_header.text.trim()});
    }
    if (_auth == 'basic') {
      final parts = _secret.text.split(':');
      if (parts.length < 2 || parts.first.isEmpty) { setState(() => _error = 'Basic Auth debe tener formato usuario:contraseña.'); return; }
      auth..clear()..addAll({'type':'basic','username':parts.first,'password':parts.skip(1).join(':')});
    }
    setState(() { _busy = true; _error = null; });
    try {
      final payload = <String,dynamic>{'label':label,'base_url':uri.toString(),'auth':auth,'allow_write':_allowWrite};
      if (_protocol == 'openapi') {
        dynamic spec;
        try { spec = jsonDecode(_document.text); } catch (_) { throw StateError('OpenAPI debe ser JSON válido.'); }
        if (spec is! Map<String,dynamic>) throw StateError('El documento OpenAPI debe ser un objeto JSON.');
        payload['document'] = spec;
        await _request('/v1/integrations/protocols/import-openapi', method:'POST', body:payload);
      } else {
        payload['protocol'] = _protocol;
        await _request('/v1/integrations/protocols', method:'POST', body:payload);
      }
      _label.clear(); _secret.clear(); _document.clear();
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Conector registrado.')));
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _delete(Map<String,dynamic> item) async {
    final id = item['id'];
    if (id is! String) return;
    final yes = await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('Eliminar conector'),
      content:Text('¿Eliminar ' + (item['label']?.toString() ?? 'este conector') + '?'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Eliminar'))],
    ));
    if (yes != true) return;
    try { await _request('/v1/integrations/protocols/' + id, method:'DELETE'); await _load(); }
    catch(e) { if(mounted)setState(()=>_error=e.toString()); }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Conectores universales',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:6),
    const Text('Conecta APIs compatibles con SOAP, JSON-RPC, XML-RPC y OpenAPI 3.0/3.1 mediante las rutas protegidas de Sara.'),
    const SizedBox(height:16),
    DropdownButtonFormField<String>(value:_protocol,decoration:const InputDecoration(labelText:'Protocolo'),items:const[
      DropdownMenuItem(value:'openapi',child:Text('OpenAPI 3.0 / 3.1 (JSON)')),
      DropdownMenuItem(value:'soap',child:Text('SOAP 1.1 / 1.2')),
      DropdownMenuItem(value:'jsonrpc',child:Text('JSON-RPC 2.0')),
      DropdownMenuItem(value:'xmlrpc',child:Text('XML-RPC')),
    ],onChanged:_busy?null:(v)=>setState(()=>_protocol=v??'openapi')),
    const SizedBox(height:10),
    TextField(controller:_label,decoration:const InputDecoration(labelText:'Nombre del servicio')),
    const SizedBox(height:10),
    TextField(controller:_url,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'URL base HTTPS')),
    const SizedBox(height:10),
    DropdownButtonFormField<String>(value:_auth,decoration:const InputDecoration(labelText:'Autenticación'),items:const[
      DropdownMenuItem(value:'none',child:Text('Sin autenticación')),
      DropdownMenuItem(value:'bearer',child:Text('Bearer token')),
      DropdownMenuItem(value:'api_key',child:Text('API Key')),
      DropdownMenuItem(value:'basic',child:Text('Basic Auth')),
    ],onChanged:_busy?null:(v)=>setState(()=>_auth=v??'none')),
    if(_auth!='none')...[
      const SizedBox(height:10),
      TextField(controller:_secret,obscureText:true,decoration:InputDecoration(labelText:_auth=='basic'?'Usuario:contraseña':'Credencial API')),
    ],
    if(_auth=='api_key')...[
      const SizedBox(height:10),
      TextField(controller:_header,decoration:const InputDecoration(labelText:'Nombre del encabezado')),
    ],
    if(_protocol=='openapi')...[
      const SizedBox(height:10),
      TextField(controller:_document,minLines:5,maxLines:12,decoration:const InputDecoration(labelText:'Documento OpenAPI JSON',hintText:'Pega el documento OpenAPI 3.0/3.1',alignLabelWithHint:true)),
    ],
    SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Permitir operaciones de escritura'),subtitle:const Text('Desactivado por defecto; las operaciones requieren confirmación.'),value:_allowWrite,onChanged:_busy?null:(v)=>setState(()=>_allowWrite=v)),
    FilledButton.icon(onPressed:_busy?null:_create,icon:_busy?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.add_link),label:const Text('Registrar conector')),
    if(_error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
    const Divider(height:32),
    Row(children:[Expanded(child:Text('Mis conectores',style:Theme.of(context).textTheme.titleMedium)),IconButton(onPressed:_loading?null:_load,icon:const Icon(Icons.refresh),tooltip:'Actualizar')]),
    if(_loading)const Center(child:Padding(padding:EdgeInsets.all(20),child:CircularProgressIndicator()))
    else if(_items.isEmpty)const Text('Aún no tienes conectores universales registrados.')
    else ..._items.map((item)=>Card(child:ListTile(
      leading:const Icon(Icons.api),
      title:Text(item['label']?.toString()??'API'),
      subtitle:Text((item['protocol']?.toString()??'')+' · '+(item['base_url']?.toString()??'')),
      trailing:IconButton(tooltip:'Eliminar',icon:const Icon(Icons.delete_outline),onPressed:()=>_delete(item)),
    ))),
    const SizedBox(height:12),
    const Text('La API valida Firebase, propiedad de la cuenta y dominios permitidos. Si el dominio no está autorizado en staging, el servidor rechazará el registro. No introduzcas claves de producción.'),
  ]);
}
