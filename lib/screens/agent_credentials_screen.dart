import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import '../services/agent_credentials_service.dart';

class AgentCredentialsScreen extends StatefulWidget {
  const AgentCredentialsScreen({super.key, required this.authGateway});
  final AuthGateway authGateway;

  @override
  State<AgentCredentialsScreen> createState() => _AgentCredentialsScreenState();
}

class _AgentCredentialsScreenState extends State<AgentCredentialsScreen> {
  late final AgentCredentialService _service;
  StreamSubscription<void>? _changes;
  List<AgentCredential> _credentials = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = AgentCredentialService(authGateway: widget.authGateway);
    _changes = _service.changes.listen((_) => _load());
    _start();
  }

  Future<void> _start() async {
    await _service.connectRealtime();
    await _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final rows = await _service.list();
      if (mounted) setState(() => _credentials = rows);
    } catch (error) {
      if (mounted) setState(() => _error = error is HttpException ? error.message : 'No se pudieron cargar las credenciales.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addCredential() async {
    final label = TextEditingController();
    final website = TextEditingController(text: 'https://');
    final username = TextEditingController();
    final password = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Agregar credencial'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: label, decoration: const InputDecoration(labelText: 'Nombre'), validator: (v) => v == null || v.trim().isEmpty ? 'Escribe un nombre' : null),
            TextFormField(controller: website, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Sitio web HTTPS'), validator: (v) { final u = Uri.tryParse(v ?? ''); return u == null || u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty || u.hasPort ? 'Usa una dirección HTTPS válida' : null; }),
            TextFormField(controller: username, decoration: const InputDecoration(labelText: 'Usuario o correo'), validator: (v) => v == null || v.trim().isEmpty ? 'Escribe el usuario' : null),
            TextFormField(controller: password, obscureText: true, enableSuggestions: false, autocorrect: false, decoration: const InputDecoration(labelText: 'Contraseña'), validator: (v) => v == null || v.isEmpty ? 'Escribe la contraseña' : null),
            const SizedBox(height: 8),
            const Text('La contraseña se cifra en el servidor y no se muestra en la lista.', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ])),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
          FilledButton(onPressed: () { if (formKey.currentState!.validate()) Navigator.pop(dialogContext, [label.text, website.text, username.text, password.text]); }, child: const Text('Guardar')),
        ],
      ),
    );
    label.dispose(); website.dispose(); username.dispose(); password.dispose();
    if (values == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.create(label: values[0], websiteUrl: values[1], username: values[2], password: values[3]);
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Credencial guardada y cifrada.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error is HttpException ? error.message : 'No se pudo guardar.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _executeApi(AgentCredential credential) async {
    final url = TextEditingController(text: '${credential.origin}/');
    final body = TextEditingController();
    String method = 'GET';
    String authScheme = 'bearer';
    final request = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Preparar solicitud: ${credential.label}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Solo se permite el mismo dominio guardado: ${credential.origin}', style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              TextField(controller: url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'URL HTTPS de la API')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: method,
                decoration: const InputDecoration(labelText: 'Método HTTP'),
                items: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                onChanged: (v) => setDialogState(() => method = v ?? 'GET'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: authScheme,
                decoration: const InputDecoration(labelText: 'Autenticación'),
                items: const [
                  DropdownMenuItem(value: 'bearer', child: Text('Bearer token (campo contraseña)')),
                  DropdownMenuItem(value: 'basic', child: Text('HTTP Basic (usuario y contraseña)')),
                ],
                onChanged: (v) => setDialogState(() => authScheme = v ?? 'bearer'),
              ),
              const SizedBox(height: 8),
              TextField(controller: body, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'Cuerpo JSON (opcional)')),
              const SizedBox(height: 8),
              const Text('La credencial se añade en el servidor. Nunca se muestra ni se envía al modelo de IA.', style: TextStyle(fontSize: 12, color: Colors.white70)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
            FilledButton(onPressed: () {
              final parsed = Uri.tryParse(url.text.trim());
              if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty || parsed.userInfo.isNotEmpty || parsed.hasPort || parsed.origin != credential.origin) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('La URL debe usar HTTPS y el mismo dominio de la credencial.')));
                return;
              }
              if (body.text.trim().isNotEmpty && !['POST', 'PUT', 'PATCH'].contains(method)) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('El cuerpo solo se permite con POST, PUT o PATCH.')));
                return;
              }
              Navigator.pop(dialogContext, {'url': url.text.trim(), 'method': method, 'auth_scheme': authScheme, 'body': body.text.trim()});
            }, child: const Text('Continuar')),
          ],
        ),
      ),
    );
    url.dispose();
    body.dispose();
    if (request == null || !mounted) return;

    final changesData = request['method'] != 'GET';
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Autorizar ejecución'),
        content: SelectableText(
          'Se enviará una solicitud autenticada con la credencial "${credential.label}".\n\nMétodo: ${request['method']}\nURL: ${request['url']}\nAutenticación: ${request['auth_scheme']}\n\n${changesData ? 'ATENCIÓN: esta solicitud puede modificar o eliminar datos en el servicio.' : 'Esta solicitud consulta datos del servicio.'}\n\n¿Autorizas esta solicitud?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Autorizar y ejecutar')),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final requestBody = (request['body'] as String).isEmpty ? null : request['body'] as String;
      final requestHeaders = requestBody == null
          ? const <String, String>{}
          : const {'content-type': 'application/json', 'accept': 'application/json'};
      final approvalId = await _service.prepareApi(
        credentialId: credential.id,
        url: request['url'] as String,
        method: request['method'] as String,
        authScheme: request['auth_scheme'] as String,
        body: requestBody,
        headers: requestHeaders,
      );
      final result = await _service.executeApi(
        credentialId: credential.id,
        url: request['url'] as String,
        method: request['method'] as String,
        authScheme: request['auth_scheme'] as String,
        approvalId: approvalId,
        body: requestBody,
        headers: requestHeaders,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Resultado de la API'),
          content: SingleChildScrollView(child: SelectableText(const JsonEncoder.withIndent('  ').convert(result))),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cerrar'))],
        ),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error is HttpException ? error.message : 'No se pudo ejecutar la solicitud.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteCredential(AgentCredential credential) async {
    final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('Eliminar credencial'),
      content: Text('Se eliminará ${credential.label} del servidor AI Agent Ultimate y dejará de aparecer en los dispositivos sincronizados. Esta acción no se puede deshacer.'),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Eliminar'))],
    ));
    if (confirmed != true) return;
    try {
      await _service.delete(credential.id);
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Credencial eliminada del servidor.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error is HttpException ? error.message : 'No se pudo eliminar.')));
    }
  }

  @override
  void dispose() {
    _changes?.cancel();
    unawaited(_service.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(padding: const EdgeInsets.all(20), children: [
      const Text('AI Agent Ultimate Credentials', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      const Text('Guarda credenciales de sitios web en tu bóveda cifrada. Los cambios se sincronizan con tus otros dispositivos mientras estén conectados.'),
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: _saving ? null : _addCredential, icon: const Icon(Icons.add), label: Text(_saving ? 'Guardando…' : 'Agregar credencial')),
      const SizedBox(height: 12),
      if (_error != null) Text(_error!, style: const TextStyle(color: Colors.redAccent)),
      if (_loading) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
      if (!_loading && _credentials.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Todavía no tienes credenciales guardadas.', textAlign: TextAlign.center)),
      for (final item in _credentials) Card(child: ListTile(
        leading: const Icon(Icons.key_outlined),
        title: Text(item.label),
        subtitle: Text(item.origin),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Usar en API', icon: const Icon(Icons.play_circle_outline), onPressed: _saving ? null : () => _executeApi(item)),
          IconButton(tooltip: 'Eliminar credencial', icon: const Icon(Icons.delete_outline, color: Colors.redAccent), onPressed: () => _deleteCredential(item)),
        ]),
      )),
      const SizedBox(height: 8),
      TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Actualizar lista')),
    ]),
  );
}
