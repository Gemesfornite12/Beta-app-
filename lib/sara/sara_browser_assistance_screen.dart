import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';

/// Two-mode, owner-authenticated browser assistance for Sara.
/// OTP, passwords, CAPTCHA, recovery codes and payment fields are always
/// completed directly by the user in the live browser view.
class SaraBrowserAssistanceScreen extends StatefulWidget {
  const SaraBrowserAssistanceScreen({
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

  static const productionUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraBrowserAssistanceScreen> createState() =>
      _SaraBrowserAssistanceScreenState();
}

class _SaraBrowserAssistanceScreenState
    extends State<SaraBrowserAssistanceScreen> {
  late final Uri _baseUri =
      widget.baseUri ?? Uri.parse(SaraBrowserAssistanceScreen.productionUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final _url = TextEditingController();
  final _scope = TextEditingController();
  WebViewController? _web;
  String? _sessionId;
  String? _pageTitle;
  String _mode = 'guide';
  String? _status;
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    _scope.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final token = await widget.tokenProvider!();
      if (token.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return token;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != widget.uid) {
      throw StateError('Inicia sesión para usar el navegador de Sara.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return token;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ||
        _baseUri.userInfo.isNotEmpty) {
      throw StateError('Sara está configurada para producción.');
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
            .post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 90))
        : await _client.get(uri, headers: headers)
            .timeout(const Duration(seconds: 30));
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = data['error'] is String ? data['error'] as String : 'request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return data;
  }

  Future<void> _start() async {
    if (_busy) return;
    final target = Uri.tryParse(_url.text.trim());
    final task = _scope.text.trim();
    if (target == null || target.scheme != 'https' || target.host.isEmpty) {
      setState(() => _status = 'Introduce una dirección HTTPS válida.');
      return;
    }
    if (task.isEmpty || task.length > 300) {
      setState(() => _status = 'Describe la tarea (máximo 300 caracteres).');
      return;
    }
    await _run(() async {
      final result = await _request('/v1/browser/sessions',
          method: 'POST',
          body: {'url': target.toString(), 'mode': _mode, 'task_scope': task});
      final id = result['session_id'];
      final live = result['live_view_url'];
      if (id is! String || live is! String || !live.startsWith('https://live.browser.run/')) {
        throw StateError('La sesión no devolvió un enlace seguro de navegador.');
      }
      _sessionId = id;
      _pageTitle = result['title'] as String? ?? target.host;
      _setLiveView(live);
      _status = 'Sesión activa. Completa personalmente cualquier OTP o CAPTCHA.';
    });
  }

  void _setLiveView(String url) {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final next = Uri.tryParse(request.url);
          if (next == null ||
              next.scheme != 'https' ||
              next.host != 'live.browser.run') {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onWebResourceError: (error) {
          if (mounted && error.isForMainFrame == true) {
            setState(() => _status =
                'No se pudo cargar Live View. Actualiza la sesión.');
          }
        },
      ))
      ..loadRequest(Uri.parse(url));
    setState(() => _web = controller);
  }

  Future<void> _refresh() async {
    final id = _sessionId;
    if (id == null) return;
    await _run(() async {
      final result = await _request('/v1/browser/sessions/$id');
      final live = result['live_view_url'];
      if (live is String && live.startsWith('https://live.browser.run/')) {
        _pageTitle = result['title'] as String? ?? _pageTitle;
        _setLiveView(live);
      }
      _status = 'Sesión actualizada.';
    });
  }

  Future<void> _navigate() async {
    final id = _sessionId;
    if (id == null) return;
    final target = Uri.tryParse(_url.text.trim());
    if (target == null || target.scheme != 'https') {
      setState(() => _status = 'Solo se permiten direcciones HTTPS.');
      return;
    }
    await _run(() async {
      final result = await _request('/v1/browser/sessions/$id/navigate',
          method: 'POST', body: {'url': target.toString()});
      final live = result['live_view_url'];
      if (live is String && live.startsWith('https://live.browser.run/')) {
        _pageTitle = result['title'] as String? ?? _pageTitle;
        _setLiveView(live);
      }
      _status = 'Página actualizada.';
    });
  }

  Future<void> _setMode(String mode) async {
    final id = _sessionId;
    if (id == null || mode == _mode) {
      setState(() => _mode = mode);
      return;
    }
    await _run(() async {
      await _request('/v1/browser/sessions/$id/mode',
          method: 'POST', body: {'mode': mode});
      setState(() => _mode = mode);
      _status = mode == 'guide'
          ? 'Modo guía: tú controlas la página.'
          : 'Modo automático limitado: Sara solo puede completar campos no sensibles y acciones permitidas.';
    });
  }

  Future<void> _nextStep() async {
    final id = _sessionId;
    if (id == null || _mode != 'do_it_for_me') return;
    await _run(() async {
      final result =
          await _request('/v1/browser/sessions/$id/step', method: 'POST');
      final action = result['action'];
      final question = result['question'];
      _status = question is String
          ? question
          : action == 'done'
              ? 'Sara indica que la tarea llegó a su fin. Revisa el resultado en la página.'
              : 'Sara completó un paso permitido. Revisa la página antes de continuar.';
      final live = result['live_view_url'];
      if (live is String && live.startsWith('https://live.browser.run/')) {
        _setLiveView(live);
      }
    });
  }

  Future<void> _close() async {
    final id = _sessionId;
    if (id == null) return;
    await _run(() async {
      await _request('/v1/browser/sessions/$id/close', method: 'POST');
      _sessionId = null;
      _web = null;
      _status = 'Sesión cerrada.';
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() => _status =
            error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _sessionId != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Navegador de Sara'),
        actions: [
          if (active)
            IconButton(
              tooltip: 'Actualizar sesión',
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          if (active)
            IconButton(
              tooltip: 'Cerrar sesión',
              onPressed: _busy ? null : _close,
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Keep the browser comfortable on wide iPad layouts while
            // allowing the phone layout to use the full available width.
            final contentWidth = constraints.maxWidth > 1200
                ? 1200.0
                : constraints.maxWidth;
            return Center(
              child: SizedBox(
                width: contentWidth,
                child: Column(
          children: [
            if (!active) ...[
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('¿Cómo quieres que Sara te ayude?',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                            value: 'guide',
                            icon: Icon(Icons.support_agent),
                            label: Text('Guíame')),
                        ButtonSegment(
                            value: 'do_it_for_me',
                            icon: Icon(Icons.auto_awesome),
                            label: Text('Hazlo por mí')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: _busy
                          ? null
                          : (values) => setState(() => _mode = values.first),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _url,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Página web HTTPS',
                        hintText: 'https://sitio-oficial.example/registro',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _scope,
                      maxLength: 300,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: '¿Qué quieres hacer?',
                        hintText: 'Ayúdame a crear una cuenta en este sitio',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _start,
                      icon: const Icon(Icons.open_in_browser),
                      label: const Text('Iniciar sesión de navegador'),
                    ),
                  ],
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_pageTitle ?? 'Sesión activa',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'guide', label: Text('Guíame')),
                        ButtonSegment(value: 'do_it_for_me', label: Text('Hazlo por mí')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: _busy
                          ? null
                          : (values) => _setMode(values.first),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _url,
                            keyboardType: TextInputType.url,
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'https://...',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Ir',
                          onPressed: _busy ? null : _navigate,
                          icon: const Icon(Icons.arrow_forward),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _web == null
                    ? const Center(child: CircularProgressIndicator())
                    : WebViewWidget(controller: _web!),
              ),
              if (_mode == 'do_it_for_me')
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _nextStep,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Sara: ejecutar siguiente paso permitido'),
                  ),
                ),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Text(
                  _status!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
