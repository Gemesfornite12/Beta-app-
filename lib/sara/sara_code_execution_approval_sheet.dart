import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// One-time, user-confirmed code execution approval inside Sara's Flutter app.
/// The backend remains staging-only and the runner must attest sandbox enforcement.
class SaraCodeExecutionApprovalSheet extends StatefulWidget {
  const SaraCodeExecutionApprovalSheet({
    super.key,
    required this.uid,
    required this.language,
    required this.code,
    required this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final String uid;
  final String language;
  final String code;
  final Uri baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  @override
  State<SaraCodeExecutionApprovalSheet> createState() =>
      _SaraCodeExecutionApprovalSheetState();
}

class _SaraCodeExecutionApprovalSheetState
    extends State<SaraCodeExecutionApprovalSheet> {
  late final http.Client _client = widget.client ?? http.Client();
  String? _approvalId;
  String? _codeHash;
  String? _expiresAt;
  Map<String, dynamic> _policy = const {};
  String? _output;
  String? _error;
  String _status = 'preparing';
  bool _reviewed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para autorizar código.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    const allowedHosts = {
      'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
      'ai-agent-ultimate.gonzalez24029.workers.dev',
    };
    if (widget.baseUri.scheme != 'https' ||
        !allowedHosts.contains(widget.baseUri.host) ||
        widget.baseUri.userInfo.isNotEmpty ||
        widget.baseUri.hasQuery ||
        widget.baseUri.hasFragment) {
      throw StateError('Worker HTTPS oficial no válido.');
    }
    final token = await _token();
    final response = await _client
        .post(
          widget.baseUri.resolve(path),
          headers: {
            'accept': 'application/json',
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Respuesta inválida del servidor.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  Future<void> _prepare() async {
    if (widget.language != 'javascript' && widget.language != 'python') {
      setState(() {
        _status = 'unsupported';
        _error = 'El ejecutor staging solo admite JavaScript y Python.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _request(
        '/v1/executor/code/prepare',
        body: {'language': widget.language, 'code': widget.code},
      );
      final preview = result['code_preview'];
      final id = result['approval_id'];
      final hash = result['code_hash'];
      final policy = result['policy'];
      if (result['status'] != 'approval_required' ||
          preview is! String ||
          preview != widget.code ||
          id is! String ||
          !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id) ||
          hash is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
          policy is! Map<String, dynamic>) {
        throw StateError('La vista previa no coincide exactamente con el código enviado.');
      }
      if (!mounted) return;
      setState(() {
        _approvalId = id;
        _codeHash = hash;
        _policy = policy;
        _expiresAt = result['expires_at'] as String?;
        _status = 'pending';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'error';
          _error = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final id = _approvalId;
    final hash = _codeHash;
    if (id == null || hash == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _request(
        '/v1/executor/code/reject',
        body: {'approval_id': id, 'code_hash': hash},
      );
      if (!mounted) return;
      setState(() => _status = 'rejected');
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approve() async {
    final id = _approvalId;
    final hash = _codeHash;
    if (id == null || hash == null || !_reviewed || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = 'dispatching';
    });
    try {
      final result = await _request(
        '/v1/executor/code/approve',
        body: {'approval_id': id, 'code_hash': hash},
      );
      final sandboxEnforced = result['sandbox_enforced'] == true;
      final status = result['status'];
      if (!sandboxEnforced) {
        throw StateError('El ejecutor no confirmó el aislamiento. Resultado no considerado seguro.');
      }
      if (status == 'completed') {
        final stdout = result['stdout'] is String ? result['stdout'] as String : '';
        final stderr = result['stderr'] is String ? result['stderr'] as String : '';
        final exitCode = result['exit_code'];
        if (!mounted) return;
        setState(() {
          _status = 'completed';
          _output = [
            if (stdout.isNotEmpty) 'SALIDA\n$stdout',
            if (stderr.isNotEmpty) 'ERRORES\n$stderr',
            if (exitCode != null) 'Código de salida: $exitCode',
          ].join('\n\n');
          if (_output!.isEmpty) _output = 'El ejecutor confirmó la ejecución aislada.';
        });
      } else if (status == 'submitted') {
        if (mounted) setState(() => _status = 'submitted');
      } else {
        throw StateError('El ejecutor devolvió un estado no reconocido.');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'failed';
          _error = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _policyValue(String key, String fallback) =>
      _policy[key]?.toString() ?? fallback;

  @override
  Widget build(BuildContext context) {
    final terminal = const {'completed', 'submitted', 'rejected'}.contains(_status);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Autorizar código de Sara',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: terminal ? () => Navigator.of(context).pop() : null,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text('Lenguaje: ${widget.language.toUpperCase()}'),
              const SizedBox(height: 12),
              const Text('Vista previa exacta',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 260),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF171522),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    widget.code,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Límites de seguridad',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              _PolicyLine('Entorno', _policyValue('environment', 'staging')),
              _PolicyLine('Red', _policyValue('network_access', 'false')),
              _PolicyLine('Secretos', _policyValue('secrets_access', 'false')),
              _PolicyLine('Archivos', _policyValue('filesystem', 'efímeros')),
              _PolicyLine('Tiempo máximo', '${_policyValue('max_runtime_ms', '5000')} ms'),
              _PolicyLine('Memoria', '${_policyValue('memory_mb', '64')} MB'),
              _PolicyLine('Salida máxima', '${_policyValue('max_output_bytes', '16000')} bytes'),
              if (_expiresAt != null) ...[
                const SizedBox(height: 6),
                Text('Esta autorización caduca: $_expiresAt',
                    style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ],
              if (_status == 'preparing' || _busy && _status == 'preparing')
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: LinearProgressIndicator(),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ],
              if (_status == 'pending') ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const ValueKey('sara-code-reviewed'),
                  contentPadding: EdgeInsets.zero,
                  value: _reviewed,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _reviewed = value ?? false),
                  title: const Text('He revisado el código y los límites de seguridad.'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('sara-code-reject'),
                        onPressed: _busy ? null : _reject,
                        child: const Text('Rechazar'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('sara-code-approve'),
                        onPressed: !_reviewed || _busy ? null : _approve,
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Autorizar y ejecutar'),
                      ),
                    ),
                  ],
                ),
              ],
              if (_status == 'completed') ...[
                const SizedBox(height: 14),
                const Text('Ejecución confirmada por el entorno aislado.',
                    style: TextStyle(color: Colors.greenAccent)),
                if (_output != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(_output!,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cerrar'),
                  ),
                ),
              ],
              if (_status == 'submitted') ...[
                const SizedBox(height: 12),
                const Text('El runner aceptó la tarea, pero todavía no confirmó que terminó.',
                    style: TextStyle(color: Colors.orangeAccent)),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cerrar'),
                  ),
                ),
              ],
              if (_status == 'rejected') ...[
                const SizedBox(height: 12),
                const Text('Solicitud rechazada. El código no fue ejecutado.'),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cerrar'),
                  ),
                ),
              ],
              if (_status == 'error' || _status == 'failed') ...[
                const SizedBox(height: 12),
                const Text(
                  'No se confirmó una ejecución segura. No vuelvas a enviar automáticamente esta solicitud.',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cerrar'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PolicyLine extends StatelessWidget {
  const _PolicyLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white70))),
            Flexible(
              child: Text(value, textAlign: TextAlign.end,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
}
