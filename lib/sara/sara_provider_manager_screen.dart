import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Admin UI backed by server-side Firebase UID allowlisting.
class SaraProviderManagerScreen extends StatefulWidget {
  const SaraProviderManagerScreen({super.key, required this.baseUri, required this.client, this.tokenProvider});
  final Uri baseUri;
  final http.Client client;
  final Future<String> Function()? tokenProvider;
  @override
  State<SaraProviderManagerScreen> createState() => _SaraProviderManagerScreenState();
}

class _SaraProviderManagerScreenState extends State<SaraProviderManagerScreen> {
  List<Map<String, dynamic>> _providers = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesiÃ³n.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesiÃ³n para administrar proveedores.');
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesiÃ³n.');
    return value;
  }

  Future<Map<String, dynamic>> _request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    final expectedHost = Uri.parse('https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev').host;
    if (widget.baseUri.scheme != 'https' || widget.baseUri.host != expectedHost || widget.baseUri.userInfo.isNotEmpty) {
      throw StateError('Sara estÃ¡ configurada para el entorno staging.');
    }
    final token = await _token();
    final uri = widget.baseUri.resolve(path);
    final headers = <String, String>{'accept': 'application/json', 'authorization': 'Bearer $token', if (body != null) 'content-type': 'application/json'};
    final encoded = body == null ? null : jsonEncode(body);
    final response = method == 'POST'
        ? await widget.client.post(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 30))
        : method == 'PATCH'
            ? await widget.client.patch(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 30))
            : await widget.client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Respuesta invÃ¡lida del servidor.');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'provider_manager_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await _request('/v1/admin/signup-providers');
      final raw = data['providers'];
      if (raw is! List) throw StateError('El catÃ¡logo administrativo no es vÃ¡lido.');
      final providers = raw.whereType<Map<String, dynamic>>().toList(growable: false);
      if (!mounted) return;
      setState(() { _providers = providers; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _error = error.toString().replaceFirst('Bad state: ', ''); });
    }
  }

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _edit({Map<String, dynamic>? provider}) async {
    final editing = provider != null;
    final id = TextEditingController(text: provider?['id'] as String? ?? '');
    final label = TextEditingController(text: provider?['label'] as String? ?? '');
    final category = TextEditingController(text: provider?['category'] as String? ?? 'email');
    final hosts = TextEditingController(text: ((provider?['allowed_hosts'] as List?) ?? const []).join(', '));
    final markers = TextEditingController(text: ((provider?['success_markers'] as List?) ?? const []).join('\n'));
    final order = TextEditingController(text: '${provider?['sort_order'] ?? 100}');
    var enabled = provider?['enabled'] != false;
    var verification = provider?['verification_enabled'] == true;
    var status = provider?['adapter_status'] == 'validated' ? 'validated' : provider?['adapter_status'] == 'candidate' ? 'candidate' : 'guided_only';
    final formKey = GlobalKey<FormState>();
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(editing ? 'Editar proveedor' : 'Agregar proveedor'),
          content: SizedBox(width: 520, child: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: id, enabled: !editing, decoration: const InputDecoration(labelText: 'ID Ãºnico (ej. discord)'), validator: (v) => v != null && RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(v.trim()) ? null : 'ID invÃ¡lido'),
            TextFormField(controller: label, decoration: const InputDecoration(labelText: 'Nombre visible'), validator: (v) => v == null || v.trim().isEmpty ? 'Campo obligatorio' : null),
            TextFormField(controller: category, decoration: const InputDecoration(labelText: 'CategorÃ­a'), validator: (v) => v == null || v.trim().isEmpty ? 'Campo obligatorio' : null),
            TextFormField(controller: hosts, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Dominios exactos (separados por coma)', helperText: 'Ej. accounts.example.com, example.com. Sin comodines.'), validator: (v) => v == null || v.trim().isEmpty ? 'Agrega dominios' : null),
            TextFormField(controller: markers, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Frases de Ã©xito (una por lÃ­nea)'), validator: (v) => v == null || v.trim().isEmpty ? 'Agrega frases' : null),
            TextFormField(controller: order, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Orden'), validator: (v) => int.tryParse(v ?? '') == null ? 'NÃºmero invÃ¡lido' : null),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Proveedor habilitado'), value: enabled, onChanged: (v) => setDialogState(() => enabled = v)),
            DropdownButtonFormField<String>(value: status, decoration: const InputDecoration(labelText: 'Estado del adaptador'), items: const [DropdownMenuItem(value: 'guided_only', child: Text('Solo modo guiado')), DropdownMenuItem(value: 'candidate', child: Text('Candidato experimental')), DropdownMenuItem(value: 'validated', enabled: false, child: Text('Validado (revisión técnica)'))], onChanged: (v) => setDialogState(() { status = v ?? 'guided_only'; if (status != 'candidate') verification = false; })),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Permitir verificaciÃ³n experimental'), subtitle: const Text('Solo para candidatos; no significa que estÃ© validado.'), value: verification, onChanged: status == 'candidate' ? (v) => setDialogState(() => verification = v) : null),
          ])))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
            FilledButton(onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(dialogContext, {
                'id': id.text.trim(), 'label': label.text.trim(), 'category': category.text.trim(),
                'allowed_hosts': hosts.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toList(),
                'success_markers': markers.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList(),
                'sort_order': int.parse(order.text.trim()), 'enabled': enabled,
                if (status != 'validated') 'adapter_status': status, 'verification_enabled': verification,
              });
            }, child: const Text('Guardar')),
          ],
        ),
      ),
    );
    id.dispose(); label.dispose(); category.dispose(); hosts.dispose(); markers.dispose(); order.dispose();
    if (payload == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final path = editing ? '/v1/admin/signup-providers/${provider['id']}' : '/v1/admin/signup-providers';
      await _request(path, method: editing ? 'PATCH' : 'POST', body: payload);
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Proveedor guardado.')));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sara Provider Manager'), actions: [IconButton(onPressed: _loading || _saving ? null : _load, icon: const Icon(Icons.refresh))]),
    floatingActionButton: FloatingActionButton.extended(onPressed: _saving ? null : () => _edit(), icon: const Icon(Icons.add), label: const Text('Agregar proveedor')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : _error != null
      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error!, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Reintentar'))]))
      : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
          const Text('Administra proveedores y dominios exactos. Los adaptadores nuevos permanecen experimentales hasta una revisiÃ³n tÃ©cnica separada.'),
          const SizedBox(height: 12),
          for (final provider in _providers) Card(child: ListTile(
            leading: Icon(provider['enabled'] == true ? Icons.check_circle_outline : Icons.pause_circle_outline),
            title: Text(provider['label'] as String? ?? provider['id'] as String? ?? 'Proveedor'),
            subtitle: Text('${provider['category']} Â· ${provider['adapter_status']} Â· ${provider['enabled'] == true ? 'habilitado' : 'deshabilitado'}'),
            trailing: IconButton(icon: const Icon(Icons.edit_outlined), onPressed: _saving ? null : () => _edit(provider: provider)),
            onTap: _saving ? null : () => _edit(provider: provider),
          )),
        ]),
  );
}