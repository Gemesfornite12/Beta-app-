import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// In-app Live View for the authenticated Northflank Playwright session.
/// Screenshots and input are sent only to the authenticated Worker endpoint;
/// this widget never sends manual screen captures or typed text to the model.
class SaraFreestyleSessionScreen extends StatefulWidget {
  const SaraFreestyleSessionScreen({
    super.key,
    required this.uid,
    required this.sessionId,
    required this.targetUrl,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.onResume,
  });

  final String uid;
  final String sessionId;
  final String targetUrl;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final Future<void> Function()? onResume;

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraFreestyleSessionScreen> createState() =>
      _SaraFreestyleSessionScreenState();
}

class _SaraFreestyleSessionScreenState
    extends State<SaraFreestyleSessionScreen> {
  late final Uri _baseUri =
      widget.baseUri ?? Uri.parse(SaraFreestyleSessionScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final TextEditingController _text = TextEditingController();
  Timer? _refreshTimer;
  Uint8List? _screenshot;
  String? _error;
  String _state = 'ai';
  bool _busy = true; // Disable session actions until the initial status is restored.
  bool _sendingText = false;
  bool _rightClickNext = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatus());
  }

  Future<void> _loadStatus() async {
    try {
      final result = await _postJson('status');
      if (!mounted) return;
      final state = result['state'];
      if (state == 'human' || state == 'ai') {
        setState(() {
          _state = state as String;
          _busy = false;
        });
        // The control lock is restored as soon as the authoritative session state
        // arrives; screenshot refresh must not block the user's ability to take over.
        _startRefreshTimer();
        await _refreshScreenshot(silent: true);
      } else {
        throw StateError('El servidor devolvió un estado de sesión inválido.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      // Do not allow a manual takeover to race the initial status restoration.
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _text.dispose();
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
      throw StateError('Inicia sesión para controlar el navegador de Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return value;
  }

  Future<http.Response> _postRaw(
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final expectedHost =
        Uri.parse(SaraFreestyleSessionScreen.stagingApiBaseUrl).host;
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != expectedHost ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('Esta función solo está habilitada en Sara Staging.');
    }
    final token = await _token();
    return _client
        .post(
          _baseUri.resolve('/v1/browser/playwright/session'),
          headers: {
            'accept': '*/*',
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);
  }

  Future<Map<String, dynamic>> _postJson(String action,
      {Map<String, dynamic> extra = const {}}) async {
    final response = await _postRaw({
      'action': action,
      'session_id': widget.sessionId,
      ...extra,
    });
    final decoded = _decodeJson(response.body);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        decoded['ok'] != true) {
      throw StateError(
        decoded['error'] is String
            ? decoded['error'] as String
            : 'playwright_request_failed (${response.statusCode})',
      );
    }
    return decoded;
  }

  Map<String, dynamic> _decodeJson(String value) {
    final decoded = jsonDecode(value);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    return decoded;
  }

  void _startRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _refreshScreenshot(silent: true),
    );
  }

  Future<void> _takeControl() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _postJson('manual_start');
      if (!mounted) return;
      setState(() => _state = 'human');
      await _refreshScreenshot();
      _startRefreshTimer();
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshScreenshot({bool silent = false}) async {
    try {
      final response = await _postRaw({
        'action': 'screenshot',
        'session_id': widget.sessionId,
      });
      if (response.statusCode != 200 ||
          !(response.headers['content-type'] ?? '').startsWith('image/png')) {
        throw StateError('No se pudo actualizar la captura de Chromium.');
      }
      if (mounted) {
        setState(() {
          _screenshot = response.bodyBytes;
          if (!silent) _error = null;
        });
      }
    } catch (error) {
      if (mounted && !silent) setState(() => _error = _cleanError(error));
    }
  }

  Future<void> _sendInput(Map<String, dynamic> input) async {
    if (_state != 'human') return;
    try {
      await _postJson('manual_input', extra: {'input': input});
      if (input['type'] != 'wheel') await _refreshScreenshot(silent: true);
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    }
  }

  Future<void> _sendText() async {
    final value = _text.text;
    if (value.isEmpty || _state != 'human' || _sendingText) return;
    setState(() => _sendingText = true);
    _text.clear();
    try {
      await _sendInput({'type': 'text', 'text': value});
    } finally {
      if (mounted) setState(() => _sendingText = false);
    }
  }

  Future<void> _resumeSara() async {
    if (_busy || _state != 'human') return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _postJson('manual_resume');
      if (result['same_session'] != true || result['state'] != 'ai') {
        throw StateError('El servidor no confirmó la misma sesión Chromium.');
      }
      if (mounted) {
        setState(() {
          _state = 'ai';
        });
      }
      if (widget.onResume != null) {
        await widget.onResume!.call();
        if (mounted) Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _cleanError(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closeSession() async {
    if (_busy || _state == 'closed') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cerrar sesión del navegador'),
        content: const Text('Se cerrará Chromium y se revocará el acceso a esta sesión. Sara no podrá retomarla.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Revocar sesión'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _postJson('close');
      _refreshTimer?.cancel();
      if (mounted) {
        setState(() {
          _state = 'closed';
          _screenshot = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _cleanError(Object error) =>
      error.toString().replaceFirst('Bad state: ', '');

  @override
  Widget build(BuildContext context) {
    final human = _state == 'human';
    final closed = _state == 'closed';
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Chromium en vivo')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Página: ${widget.targetUrl}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Text(
              closed
                  ? 'Sesión cerrada · acceso revocado'
                  : human
                      ? 'Control manual activo · Sara está pausada'
                      : 'Sara tiene el control de esta sesión',
              key: const ValueKey('freestyle-session-state'),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Text(_error!,
                  key: const ValueKey('freestyle-session-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_busy) const LinearProgressIndicator(),
            if (!closed && !human)
              FilledButton.icon(
                key: const ValueKey('freestyle-take-control'),
                onPressed: _busy ? null : _takeControl,
                icon: const Icon(Icons.pan_tool_alt),
                label: const Text('Tomar control manual'),
              ),
            if (closed)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('El navegador se cerró y la sesión fue revocada.')),
              )
            else if (_screenshot == null)
              const AspectRatio(
                aspectRatio: 16 / 10,
                child: Center(child: CircularProgressIndicator()),
              )
            else
              LayoutBuilder(builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = width * 900 / 1440;
                return GestureDetector(
                  key: const ValueKey('freestyle-live-screenshot'),
                  onTapDown: human ? (details) {
                    final x = (details.localPosition.dx / width * 1440)
                        .clamp(0, 1440)
                        .toDouble();
                    final y = (details.localPosition.dy / height * 900)
                        .clamp(0, 900)
                        .toDouble();
                    final button = _rightClickNext ? 'right' : 'left';
                    if (_rightClickNext) setState(() => _rightClickNext = false);
                    _sendInput({'type': 'mouse', 'x': x, 'y': y, 'button': button});
                  } : null,
                  onVerticalDragUpdate: human ? (details) {
                    _sendInput({
                      'type': 'wheel',
                      'deltaX': 0,
                      'deltaY': (details.delta.dy * 900 / height).clamp(-2000, 2000),
                    });
                  } : null,
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: Image.memory(_screenshot!, fit: BoxFit.fill,
                        gaplessPlayback: true),
                  ),
                );
              }),
            const SizedBox(height: 10),
            if (human && !closed) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('freestyle-keyboard-input'),
                      controller: _text,
                      enabled: !_sendingText,
                      decoration: const InputDecoration(
                        labelText: 'Escribir en Chromium',
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendText(),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('freestyle-send-text'),
                    onPressed: _sendingText ? null : _sendText,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final key in ['Enter', 'Tab', 'Shift+Tab', 'Escape', 'Backspace', 'Delete', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Home', 'End'])
                    OutlinedButton(
                      onPressed: () => _sendInput({'type': 'key', 'key': key}),
                      child: Text(key),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _rightClickNext = !_rightClickNext),
                    icon: const Icon(Icons.mouse),
                    label: Text(_rightClickNext ? 'Clic derecho activo' : 'Clic derecho'),
                  ),
                  OutlinedButton(
                    onPressed: () => _refreshScreenshot(),
                    child: const Text('Actualizar'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('freestyle-resume-sara'),
                onPressed: _busy ? null : _resumeSara,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Listo, Sara, retoma el control'),
              ),
              const Text(
                'La vista muestra capturas enmascaradas. Durante el control manual puedes interactuar; los campos de contraseña, correo y códigos se ocultan.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Al confirmar, Sara continúa automáticamente la tarea autorizada en esta misma sesión.',
              ),
            ],
            if (!closed)
              OutlinedButton.icon(
                key: const ValueKey('freestyle-close-session'),
                onPressed: _busy ? null : _closeSession,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Cerrar sesión y revocar acceso'),
              ),
            if (closed)
              FilledButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Volver al chat'),
              ),
          ],
        ),
      ),
    );
  }
}
