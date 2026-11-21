import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Staging-only synthetic Worker → Credential Executor bridge check.
/// This endpoint does not launch Chromium or E2B.
class SaraConnectionDiagnosticsScreen extends StatefulWidget {
  const SaraConnectionDiagnosticsScreen({super.key, required this.uid, this.baseUri, this.client, this.tokenProvider});
  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  static const stagingApiBaseUrl = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  @override
  State<SaraConnectionDiagnosticsScreen> createState() => _SaraConnectionDiagnosticsScreenState();
}

class _SaraConnectionDiagnosticsScreenState extends State<SaraConnectionDiagnosticsScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraConnectionDiagnosticsScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  bool _busy = false;
  bool? _bridgeOk;
  String? _taskId;
  String? _error;

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _getToken() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar la sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) throw StateError('Inicia sesión para ejecutar el diagnóstico.');
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar la sesión.');
    return value;
  }

  Future<void> _runBridgeCheck() async {
    if (_busy) return;
    setState(() { _busy = true; _bridgeOk = null; _taskId = null; _error = null; });
    try {
      final stagingHost = Uri.parse(SaraConnectionDiagnosticsScreen.stagingApiBaseUrl).host;
      if (_baseUri.scheme != 'https' || _baseUri.host != stagingHost || _baseUri.port != 443 ||
          _baseUri.userInfo.isNotEmpty || _baseUri.hasQuery || _baseUri.hasFragment) {
        throw StateError('Este diagnóstico solo permite el Worker HTTPS de Staging.');
      }
      final token = await _getToken();
      final response = await _client.post(
        _baseUri.resolve('/v1/executor/bridge-ping'),
        headers: {'accept': 'application/json', 'authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 30));

      Map<String, dynamic> payload;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) throw const FormatException();
        payload = decoded;
      } on FormatException {
        throw StateError('El Worker devolvió una respuesta no válida.');
      }

      final taskId = payload['task_id'];
      final challenge = payload['challenge'];
      final valid = response.statusCode == 200 && payload['ok'] == true &&
          payload['capability'] == 'signed_bridge_ping' &&
          taskId is String && taskId.isNotEmpty &&
          challenge is String && challenge.isNotEmpty;
      if (!valid) {
        final code = payload['error'] is String ? payload['error'] as String : 'bridge_check_failed';
        throw StateError('El diagnóstico respondió $code (${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() { _bridgeOk = true; _taskId = taskId; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _bridgeOk = false; _error = error.toString().replaceFirst('Bad state: ', ''); });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final success = _bridgeOk == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Diagnóstico de conexión')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [Icon(Icons.shield_outlined), SizedBox(width: 8), Text('Entorno Staging', style: TextStyle(fontWeight: FontWeight.w700))]),
              const SizedBox(height: 8),
              Text(_baseUri.host, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 12),
              const Text('Prueba sintética autenticada. No utiliza contraseñas, cookies, códigos OTP ni cuentas externas.'),
            ]),
          )),
          const SizedBox(height: 12),
          Card(child: ListTile(
            leading: Icon(success ? Icons.check_circle : Icons.cloud_outlined, color: success ? Colors.greenAccent : null),
            title: const Text('Worker → Credential Executor'),
            subtitle: Text(_bridgeOk == null ? 'Pendiente de comprobación' : success ? 'Puente firmado verificado' : 'No se pudo verificar el puente'),
          )),
          if (_taskId != null) Card(child: ListTile(
            leading: const Icon(Icons.tag), title: const Text('Identificador de prueba'), subtitle: SelectableText(_taskId!),
          )),
          const Card(child: ListTile(
            leading: Icon(Icons.language_outlined),
            title: Text('Credential Executor → E2B / Chromium'),
            subtitle: Text('Pendiente: bridge-ping no inicia E2B ni Chromium. Hace falta un probe E2B sintético independiente.'),
          )),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('sara-run-bridge-diagnostic'),
            onPressed: _busy ? null : _runBridgeCheck,
            icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.health_and_safety_outlined),
            label: Text(_busy ? 'Comprobando…' : 'Probar conexión Worker → Executor'),
          ),
          const SizedBox(height: 12),
          const Text('Esta pantalla no afirma que E2B esté conectado hasta ejecutar y verificar una prueba aislada de navegador.',
            style: TextStyle(color: Colors.white60, fontSize: 12)),
        ],
      ),
    );
  }
}
