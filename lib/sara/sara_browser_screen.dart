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
  String? _signupApprovalId;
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
      if (value.isEmpty) throw StateError('No se pudo validar tu sesiÃ³n.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesiÃ³n para usar la navegaciÃ³n de Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesiÃ³n.');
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
      throw StateError('La navegaciÃ³n estÃ¡ limitada al servidor Sara Staging.');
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
      throw StateError('Sara devolviÃ³ una respuesta invÃ¡lida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
      throw StateError('Sara respondiÃ³: $code (${response.statusCode}).');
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
      setState(() => _error = 'Escribe una direcciÃ³n HTTPS vÃ¡lida.');
      return;
    }
    final scope = _scopeController.text.trim();
    if (scope.isEmpty || scope.length > 300) {
      setState(() => _error = 'Describe la tarea que Sara debe realizar (mÃ¡ximo 300 caracteres).');
      return;
    }
    await _run(() async {
      final result = await _request(
        '/v1/browser/sessions',
        method: 'POST',
        body: {'url': target.toString(), 'mode': _mode, 'task_scope': scope},
      );
      final id = result['session_id'];
      if (id is! String || id.isEmpty) throw StateError('Sara no devolviÃ³ el identificador de la sesiÃ³n.');
      if (!mounted) return;
      setState(() {
        _sessionId = id;
        _liveViewUrl = result['live_view_url'] as String?;
        _currentUrl = result['url'] as String?;
        _pageTitle = result['title'] as String?;
        _message = _mode == 'guide'
            ? 'SesiÃ³n abierta. Sara te guiarÃ¡ y tÃº controlarÃ¡s los pasos.'
            : 'SesiÃ³n abierta. Sara puede avanzar en pasos limitados; revisa la vista antes de confirmar acciones importantes.';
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
      setState(() => _error = 'El enlace de visualizaciÃ³n de Sara no es vÃ¡lido.');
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
        message = 'Sara completÃ³ un paso. Revisa la pÃ¡gina antes del siguiente.';
      } else {
        message = 'Sara respondiÃ³ con un estado que debes revisar.';
      }
      final refreshed = await _request('/v1/browser/sessions/$id');
      if (!mounted) return;
      setState(() {
        _message = message;
        _liveViewUrl = refreshed['live_view_url'] as String?;
        _currentUrl = refreshed['url'] as String?;
        _pageTitle = refreshed['title'] as String?;
      });
    });
  }

  Future<void> _changeMode(String nextMode) async {
    final id = _sessionId;
    if (id == null || nextMode == _mode) return;
    if (nextMode == 'do_it_for_me') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Â¿Sara debe hacerlo por ti?'),
          content: Text(
            'Sara podrÃ¡ realizar pasos ordinarios dentro de esta tarea: "${_scopeController.text.trim()}". '
            'Las contraseÃ±as, cÃ³digos de verificaciÃ³n, pagos y acciones definitivas quedan bajo tu control.',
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
              ? 'Modo GuÃ­ame activado. TÃº realizarÃ¡s las acciones.'
              : 'Modo Hacerlo por mÃ­ activado para esta tarea.';
        });
      }
    });
  }


  Future<void> _approveSignupSubmission() async {
    final id = _sessionId;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Aprobar envío final de la cuenta'),
        content: Text(
          'Vas a autorizar un único envío para el registro abierto en: ${_currentUrl ?? "sitio web"}. '
          'Revisa todos los datos en el navegador en vivo. Esta aprobación no pulsa el botón ni crea la cuenta; '
          'tú debes realizar el envío final. Contraseña, códigos y CAPTCHA siguen bajo tu control.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Volver a revisar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Aprobar este envío'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      final result = await _request(
        '/v1/browser/sessions/$id/approve-signup',
        method: 'POST',
        body: {'provider': 'google', 'confirmation': 'CREAR CUENTA'},
      );
      if (!mounted) return;
      setState(() {
        _signupApprovalId = result['approval_id'] as String?;
        _message = result['status'] == 'approved_for_manual_submission'
            ? 'Aprobación registrada. Revisa la vista en vivo y pulsa tú mismo el botón final para crear la cuenta.'
            : 'Sara devolvió un estado de aprobación que debes revisar.';
      });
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
        _signupApprovalId = null;
        _liveViewUrl = null;
        _currentUrl = null;
        _pageTitle = null;
        _message = 'SesiÃ³n de navegaciÃ³n cerrada.';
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
        title: const Text('Sara Â· NavegaciÃ³n web'),
        actions: [
          if (_sessionActive)
            IconButton(
              tooltip: 'Actualizar pÃ¡gina',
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
              'La sesiÃ³n es privada y temporal. No escribas contraseÃ±as ni cÃ³digos en el chat: introdÃºcelos directamente en la vista segura del navegador.',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: _sessionActive || _busy
                  ? null
                  : () {
                      setState(() {
                        _urlController.text = 'https://accounts.google.com/signup';
                        _scopeController.text =
                            'Ayúdame a crear una cuenta de Google para Gmail. Usa únicamente los datos que te proporcione para este registro. No introduzcas contraseñas ni códigos; detente para que yo los escriba. Antes del envío final, detente y pídeme autorización explícita.';
                        _mode = 'do_it_for_me';
                        _message =
                            'Registro de Gmail preparado. Sara puede completar pasos ordinarios; tú controlarás la contraseña, verificaciones y el envío final.';
                        _error = null;
                      });
                    },
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Preparar registro de Gmail'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('sara-browser-url'),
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
              key: const ValueKey('sara-browser-scope'),
              controller: _scopeController,
              enabled: !_sessionActive && !_busy,
              maxLength: 300,
              minLines: 2,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Â¿QuÃ© quieres que haga Sara?',
                hintText: 'Ej.: revisar el estado de mi solicitud en este sitio',
                prefixIcon: Icon(Icons.task_alt),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 6),
            _modeChoice('guide', 'Guiarme', 'Sara explica los pasos; tÃº controlas el sitio.', Icons.assistant_outlined),
            _modeChoice('do_it_for_me', 'Hacerlo por mÃ­', 'Sara realiza pasos ordinarios y te pide intervenciÃ³n cuando sea necesario.', Icons.auto_awesome),
            if (!_sessionActive) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _startSession,
                icon: _busy
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.travel_explore),
                label: const Text('Iniciar navegaciÃ³n'),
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
                              _pageTitle?.isNotEmpty == true ? _pageTitle! : 'SesiÃ³n activa',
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
                      if (_mode == 'do_it_for_me' &&
                          (_currentUrl?.contains('accounts.google.com') ?? false) &&
                          (_scopeController.text.toLowerCase().contains('gmail') ||
                           _scopeController.text.toLowerCase().contains('crear una cuenta')))
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _busy ? null : _approveSignupSubmission,
                              icon: const Icon(Icons.verified_user_outlined),
                              label: Text(_signupApprovalId == null
                                  ? 'Revisar y aprobar envío final'
                                  : 'Aprobación registrada'),
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _changeMode(_mode == 'guide' ? 'do_it_for_me' : 'guide'),
                        icon: const Icon(Icons.swap_horiz),
                        label: Text(_mode == 'guide' ? 'Cambiar a Hacerlo por mÃ­' : 'Cambiar a Guiarme'),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _busy ? null : _closeSession,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('Cerrar sesiÃ³n'),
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
