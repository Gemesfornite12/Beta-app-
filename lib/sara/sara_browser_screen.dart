import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// User-visible Browser Run controls for Sara. Staging only.
class SaraBrowserScreen extends StatefulWidget {
  const SaraBrowserScreen({
    super.key,
    required this.uid,
    this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final String uid;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraBrowserScreen> createState() => _SaraBrowserScreenState();
}

class _SaraBrowserScreenState extends State<SaraBrowserScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraBrowserScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final _urlController = TextEditingController();
  final _scopeController = TextEditingController();
  String _mode = 'guide';
  String? _sessionId;
  String? _liveViewUrl;
  String? _currentUrl;
  String? _pageTitle;
  String? _message;
  String? _error;
  bool _busy = false;

  bool get _sessionActive => _sessionId != null;

  @override
  void dispose() {
    _urlController.dispose();
    _scopeController.dispose();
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
      throw StateError('Inicia sesión para usar la navegación de Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != Uri.parse(SaraBrowserScreen.stagingApiBaseUrl).host ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('La navegación está limitada al servidor Sara Staging.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final response = method == 'POST'
        ? await _client
            .post(uri, headers: headers, body: jsonEncode(body ?? const <String, dynamic>{}))
            .timeout(const Duration(seconds: 120))
        : await _client.get(uri, headers: headers).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    return decoded;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startSession() async {
    final target = Uri.tryParse(_urlController.text.trim());
    if (target == null ||
        target.scheme != 'https' ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty) {
      setState(() => _error = 'Escribe una dirección HTTPS válida.');
      return;
    }
    final scope = _scopeController.text.trim();
    if (scope.isEmpty || scope.length > 300) {
      setState(() => _error = 'Describe la tarea que Sara debe realizar (máximo 300 caracteres).');
      return;
    }
    await _run(() async {
      final result = await _request(
        '/v1/browser/sessions',
        method: 'POST',
        body: {'url': target.toString(), 'mode': _mode, 'task_scope': scope},
      );
      final id = result['session_id'];
      if (id is! String || id.isEmpty) throw StateError('Sara no devolvió el identificador de la sesión.');
      if (!mounted) return;
      setState(() {
        _sessionId = id;
        _liveViewUrl = result['live_view_url'] as String?;
        _currentUrl = result['url'] as String?;
        _pageTitle = result['title'] as String?;
        _message = _mode == 'guide'
            ? 'Sesión abierta. Sara te guiará y tú controlarás los pasos.'
            : 'Sesión abierta. Sara puede avanzar en pasos limitados; revisa la vista antes de confirmar acciones importantes.';
      });
    });
  }

  Future<void> _refreshSession() async {
    final id = _sessionId;
    if (id == null) return;
    await _run(() async {
      final result = await _request('/v1/browser/sessions/$id');
      if (!mounted) return;
      setState(() {
        _liveViewUrl = result['live_view_url'] as String?;
        _currentUrl = result['url'] as String?;
        _pageTitle = result['title'] as String?;
      });
    });
  }

  Future<void> _openLiveView() async {
    final link = _liveViewUrl;
    if (link == null) {
      await _refreshSession();
      return;
    }
    final uri = Uri.tryParse(link);
    if (uri == null || uri.scheme != 'https' || uri.host != 'live.browser.run') {
      setState(() => _error = 'El enlace de visualización de Sara no es válido.');
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      setState(() => _error = 'No se pudo abrir la vista del navegador.');
    }
  }

  Future<void> _runStep() async {
    final id = _sessionId;
    if (id == null || _mode != 'do_it_for_me') return;
    await _run(() async {
      final result = await _request('/v1/browser/sessions/$id/step', method: 'POST');
      final status = result['status'];
      String message;
      if (status == 'needs_user_input') {
        message = (result['question'] as String?) ?? 'Sara necesita un dato para continuar.';
      } else if (status == 'review_required') {
        message = (result['reason'] as String?) ?? 'Revisa el resultado antes de continuar.';
      } else if (status == 'step_executed') {
        message = 'Sara completó un paso. Revisa la página antes del siguiente.';
      } else {
        message = 'Sara respondió con un estado que debes revisar.';
      }
      if (!mounted) return;
      setState(() => _message = message);
      await _refreshSession();
    });
  }

  Future<void> _changeMode(String nextMode) async {
    final id = _sessionId;
    if (id == null || nextMode == _mode) return;
    if (nextMode == 'do_it_for_me') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('¿Sara debe hacerlo por ti?'),
          content: Text(
            'Sara podrá realizar pasos ordinarios dentro de esta tarea: "${_scopeController.text.trim()}". '
            'Las contraseñas, códigos de verificación, pagos y acciones definitivas quedan bajo tu control.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Autorizar esta tarea'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _run(() async {
      await _request('/v1/browser/sessions/$id/mode',
          method: 'POST', body: {'mode': nextMode});
      if (mounted) {
        setState(() {
          _mode = nextMode;
          _message = nextMode == 'guide'
              ? 'Modo Guíame activado. Tú realizarás las acciones.'
              : 'Modo Hacerlo por mí activado para esta tarea.';
        });
      }
    });
  }

  Future<void> _closeSession() async {
    final id = _sessionId;
    if (id == null) return;
    await _run(() async {
      await _request('/v1/browser/sessions/$id/close', method: 'POST');
      if (!mounted) return;
      setState(() {
        _sessionId = null;
        _liveViewUrl = null;
        _currentUrl = null;
        _pageTitle = null;
        _message = 'Sesión de navegación cerrada.';
      });
    });
  }

  Widget _modeChoice(String value, String title, String subtitle, IconData icon) {
    final selected = _mode == value;
    return Card(
      child: ListTile(
        leading: Icon(icon, color: selected ? Theme.of(context).colorScheme.primary : null),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: selected ? const Icon(Icons.check_circle) : const Icon(Icons.circle_outlined),
        onTap: _sessionActive || _busy ? null : () => setState(() => _mode = value),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sara · Navegación web'),
        actions: [
          if (_sessionActive)
            IconButton(
              tooltip: 'Actualizar página',
              onPressed: _busy ? null : _refreshSession,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Sara puede abrir sitios web, revisar su contenido y ayudarte a completar tareas.',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text(
              'La sesión es privada y temporal. No escribas contraseñas ni códigos en el chat: introdúcelos directamente en la vista segura del navegador.',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _urlController,
              enabled: !_sessionActive && !_busy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Sitio web',
                hintText: 'https://example.com',
                prefixIcon: Icon(Icons.language),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _scopeController,
              enabled: !_sessionActive && !_busy,
              maxLength: 300,
              minLines: 2,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: '¿Qué quieres que haga Sara?',
                hintText: 'Ej.: revisar el estado de mi solicitud en este sitio',
                prefixIcon: Icon(Icons.task_alt),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 6),
            _modeChoice('guide', 'Guiarme', 'Sara explica los pasos; tú controlas el sitio.', Icons.assistant_outlined),
            _modeChoice('do_it_for_me', 'Hacerlo por mí', 'Sara realiza pasos ordinarios y te pide intervención cuando sea necesario.', Icons.auto_awesome),
            if (!_sessionActive) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _startSession,
                icon: _busy
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.travel_explore),
                label: const Text('Iniciar navegación'),
              ),
            ],
            if (_sessionActive) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.public),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _pageTitle?.isNotEmpty == true ? _pageTitle! : 'Sesión activa',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const Chip(label: Text('Activa')),
                        ],
                      ),
                      if (_currentUrl != null) ...[
                        const SizedBox(height: 8),
                        SelectableText(_currentUrl!, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _openLiveView,
                          icon: const Icon(Icons.open_in_browser),
                          label: const Text('Abrir navegador en vivo'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_mode == 'do_it_for_me')
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _runStep,
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Sara: siguiente paso'),
                          ),
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _changeMode(_mode == 'guide' ? 'do_it_for_me' : 'guide'),
                        icon: const Icon(Icons.swap_horiz),
                        label: Text(_mode == 'guide' ? 'Cambiar a Hacerlo por mí' : 'Cambiar a Guiarme'),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _busy ? null : _closeSession,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('Cerrar sesión'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_message!),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
