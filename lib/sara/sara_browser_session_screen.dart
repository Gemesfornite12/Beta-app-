import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'sara_verified_signup_save_dialog.dart';

/// Starts an owner-scoped Browser Run session and opens its short-lived Live View.
/// The Live View capability URL is held only in memory and is never persisted.
class SaraBrowserSessionScreen extends StatefulWidget {
  const SaraBrowserSessionScreen({
    super.key,
    this.baseUri,
    this.client,
    this.tokenProvider,
  });

  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;

  @override
  State<SaraBrowserSessionScreen> createState() =>
      _SaraBrowserSessionScreenState();
}

class _SaraBrowserSessionScreenState extends State<SaraBrowserSessionScreen> {
  static const _defaultBaseUri = 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(_defaultBaseUri);
  late final http.Client _client = widget.client ?? http.Client();
  final _url = TextEditingController(text: 'https://example.com');
  final _task = TextEditingController();
  String _mode = 'guide';
  String _signupProvider = '';
  List<Map<String, dynamic>> _signupProviders = [];
  bool _providersLoading = true;
  String? _providerCatalogError;
  Map<String, dynamic>? get _selectedSignupProvider {
    for (final provider in _signupProviders) {
      if (provider['id'] == _signupProvider) return provider;
    }
    return null;
  }
  String get _signupProviderLabel =>
      _selectedSignupProvider?['label'] as String? ?? 'proveedor';
  bool get _signupVerificationAvailable =>
      _selectedSignupProvider?['verification_available'] == true;
  String? _sessionId;
  String? _liveViewUrl;
  String? _currentUrl;
  String? _error;
  String? _stepMessage;
  String _state = 'idle';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadSignupProviders();
  }

  Future<void> _loadSignupProviders() async {
    if (!_providersLoading || _providerCatalogError != null) {
      setState(() {
        _providersLoading = true;
        _providerCatalogError = null;
      });
    }
    try {
      final data = await _request('/v1/browser/providers');
      final raw = data['providers'];
      if (raw is! List) throw StateError('El catálogo de proveedores no es válido.');
      final providers = raw.whereType<Map<String, dynamic>>().where((item) {
        final id = item['id'];
        final label = item['label'];
        return id is String &&
            id.length >= 2 &&
            id.length <= 64 &&
            RegExp(r'^[a-z0-9][a-z0-9_-]+$').hasMatch(id) &&
            label is String &&
            label.isNotEmpty;
      }).toList(growable: false);
      if (!mounted) return;
      setState(() {
        _signupProviders = providers;
        if (!providers.any((item) => item['id'] == _signupProvider)) {
          _signupProvider = providers.isEmpty ? '' : providers.first['id'] as String;
        }
        _providersLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _providersLoading = false;
        _providerCatalogError = error.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _task.dispose();
    if (widget.client == null) _client.close();
    // Deliberately do not persist or log the Live View bearer URL.
    _liveViewUrl = null;
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar el navegador de Sara.');
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != Uri.parse(_defaultBaseUri).host ||
        _baseUri.userInfo.isNotEmpty) {
      throw StateError('Sara está configurada para el entorno staging.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 45))
        : await _client.get(uri, headers: headers)
            .timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Respuesta inválida del navegador.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'browser_request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  void _applySession(Map<String, dynamic> data) {
    final id = data['session_id'];
    final live = data['live_view_url'];
    final current = data['url'];
    if (id is! String || live is! String ||
        !live.startsWith('https://live.browser.run/')) {
      throw StateError('El servidor no entregó una sesión Live View válida.');
    }
    setState(() {
      _sessionId = id;
      _liveViewUrl = live;
      _currentUrl = current is String ? current : _url.text.trim();
      _state = data['state'] is String ? data['state'] as String : 'active';
    });
  }

  Future<void> _start() async {
    if (_busy) return;
    final task = _task.text.trim();
    if (task.isEmpty) {
      setState(() => _error = 'Describe qué necesitas hacer en este sitio.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final data = await _request('/v1/browser/sessions',
          method: 'POST',
          body: {
            'url': _url.text.trim(),
            'mode': _mode,
            'task_scope': task,
          });
      _applySession(data);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeMode(String mode) async {
    final id = _sessionId;
    if (id == null || _busy || mode == _mode) return;
    setState(() { _busy = true; _error = null; });
    try {
      final data = await _request('/v1/browser/sessions/$id/mode',
          method: 'POST', body: {'mode': mode});
      final confirmed = data['mode'];
      if (confirmed != mode) throw StateError('El servidor no confirmó el cambio de modo.');
      if (mounted) setState(() => _mode = mode);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    final id = _sessionId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      _applySession(await _request('/v1/browser/sessions/$id'));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _navigate() async {
    final id = _sessionId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      _applySession(await _request('/v1/browser/sessions/$id/navigate',
          method: 'POST', body: {'url': _url.text.trim()}));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openLiveView() async {
    final value = _liveViewUrl;
    if (value == null) return;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host != 'live.browser.run') {
      setState(() => _error = 'El enlace Live View no es válido.');
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      setState(() => _error = 'No se pudo abrir Live View en el navegador.');
    }
  }

  Future<void> _nextStep() async {
    final id = _sessionId;
    if (id == null || _busy || _mode != 'do_it_for_me') return;
    setState(() { _busy = true; _error = null; _stepMessage = null; });
    try {
      final data = await _request('/v1/browser/sessions/$id/step', method: 'POST');
      final status = data['status'];
      final message = status == 'needs_user_input'
          ? data['question']
          : status == 'review_required'
              ? data['reason']
              : status == 'step_executed'
                  ? 'Sara completó un paso seguro. Revisa el navegador antes de continuar.'
                  : 'Sara no realizó cambios.';
      if (mounted) setState(() => _stepMessage = message is String ? message : 'Revisa el navegador.');
      if (status == 'step_executed' && mounted) {
        final result = data['result'];
        if (result is Map<String, dynamic> && result['live_view_url'] is String) {
          _liveViewUrl = result['live_view_url'] as String;
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifySignup() async {
    final id = _sessionId;
    if (id == null || _busy || !_signupVerificationAvailable) return;
    setState(() { _busy = true; _error = null; _stepMessage = null; });
    try {
      final data = await _request('/v1/browser/sessions/$id/verify-signup',
          method: 'POST', body: {'provider': _signupProvider});
      if (data['status'] != 'verified' ||
          data['completion_id'] is! String ||
          data['origin'] is! String ||
          data['label'] is! String) {
        if (mounted) {
          setState(() => _stepMessage =
              '$_signupProviderLabel todavía no muestra una señal verificable de cuenta creada. Revisa Live View y completa cualquier paso pendiente.');
        }
        return;
      }
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Inicia sesión para continuar.');
      final saved = await showSaraVerifiedSignupSaveDialog(
        context,
        uid: user.uid,
        completionId: data['completion_id'] as String,
        label: data['label'] as String,
        origin: data['origin'] as String,
      );
      if (mounted && saved == true) {
        setState(() => _stepMessage = 'Credenciales guardadas en la bóveda cifrada.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final id = _sessionId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _request('/v1/browser/sessions/$id/close', method: 'POST');
      if (mounted) {
        setState(() {
          _sessionId = null;
          _liveViewUrl = null;
          _currentUrl = null;
          _state = 'closed';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _sessionId != null && _state == 'active';
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Sara puede abrir un sitio en un navegador remoto. Tú puedes verlo y tomar el control desde Live View.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Dirección HTTPS del sitio',
              hintText: 'https://example.com',
              prefixIcon: Icon(Icons.language),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _task,
            minLines: 2,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Tarea que quieres realizar',
              hintText: 'Ej. Ayúdame a crear una cuenta',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'guide', label: Text('Guíame'), icon: Icon(Icons.assistant)),
              ButtonSegment(value: 'do_it_for_me', label: Text('Hazlo por mí'), icon: Icon(Icons.auto_awesome)),
            ],
            selected: {_mode},
            onSelectionChanged: _busy
                ? null
                : (values) {
                    if (active) {
                      _changeMode(values.first);
                    } else {
                      setState(() => _mode = values.first);
                    }
                  },
          ),
          const SizedBox(height: 8),
          const Text(
            'El modo se aplica al iniciar la sesión. Los envíos sensibles y las verificaciones de seguridad siguen requiriendo tu intervención.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 16),
          if (!active)
            FilledButton.icon(
              onPressed: _busy ? null : _start,
              icon: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.open_in_browser),
              label: const Text('Iniciar navegador de Sara'),
            )
          else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.public),
                title: Text(_currentUrl ?? 'Sesión activa'),
                subtitle: Text('Tarea: ${_task.text.trim()}'),
                trailing: const Icon(Icons.circle, color: Colors.green, size: 12),
              ),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : _openLiveView,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Ver y controlar navegador'),
            ),
            if (_mode == 'do_it_for_me')
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _nextStep,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Sara: siguiente paso'),
              ),
            if (_providersLoading)
              const Center(child: CircularProgressIndicator())
            else if (_providerCatalogError != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('No se pudo cargar el catálogo: $_providerCatalogError'),
                  TextButton.icon(
                    onPressed: _busy ? null : _loadSignupProviders,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Volver a cargar proveedores'),
                  ),
                ],
              )
            else if (_signupProviders.isEmpty)
              const Text('Todavía no hay proveedores habilitados en el catálogo de Sara.')
            else ...[
              DropdownButtonFormField<String>(
                value: _signupProvider.isEmpty ? null : _signupProvider,
                decoration: const InputDecoration(
                  labelText: 'Proveedor de la cuenta',
                  border: OutlineInputBorder(),
                ),
                items: _signupProviders.map((provider) {
                  final label = provider['label'] as String;
                  final verification = provider['verification_available'] == true;
                  final status = provider['verification_status'];
                  final suffix = !verification
                      ? ' · modo guiado'
                      : status == 'candidate'
                          ? ' · experimental'
                          : '';
                  return DropdownMenuItem<String>(
                    value: provider['id'] as String,
                    child: Text(
                      '$label$suffix',
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(growable: false),
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) setState(() => _signupProvider = value);
                      },
              ),
              if (_signupVerificationAvailable)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _verifySignup,
                  icon: const Icon(Icons.verified_user_outlined),
                  label: Text('Verificar cuenta $_signupProviderLabel creada'),
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Este proveedor está disponible en modo guiado. Sara no confirmará la creación ni guardará credenciales hasta validar su adaptador.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy ? null : _loadSignupProviders,
                  icon: const Icon(Icons.sync),
                  label: const Text('Actualizar catálogo'),
                ),
              ),
            ],
            if (_stepMessage != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_stepMessage!),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar sesión'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _navigate,
              icon: const Icon(Icons.navigation),
              label: const Text('Ir a otra dirección permitida'),
            ),
            TextButton.icon(
              onPressed: _busy ? null : _close,
              icon: const Icon(Icons.close),
              label: const Text('Cerrar sesión'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
).hasMatch(id) &&
            label is String &&
            label.isNotEmpty;
      }).toList(growable: false);
      if (!mounted) return;
      setState(() {
        _signupProviders = providers;
        if (!providers.any((item) => item['id'] == _signupProvider)) {
          _signupProvider = providers.isEmpty ? '' : providers.first['id'] as String;
        }
        _providersLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _providersLoading = false;
        _providerCatalogError = error.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _task.dispose();
    if (widget.client == null) _client.close();
    // Deliberately do not persist or log the Live View bearer URL.
    _liveViewUrl = null;
    super.dispose();
  }

  Future<String> _token() async {
    if (widget.tokenProvider != null) {
      final value = await widget.tokenProvider!();
      if (value.isEmpty) throw StateError('No se pudo validar tu sesión.');
      return value;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Inicia sesión para usar el navegador de Sara.');
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != Uri.parse(_defaultBaseUri).host ||
        _baseUri.userInfo.isNotEmpty) {
      throw StateError('Sara está configurada para el entorno staging.');
    }
    final token = await _token();
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    final response = method == 'POST'
        ? await _client.post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 45))
        : await _client.get(uri, headers: headers)
            .timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Respuesta inválida del navegador.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'browser_request_failed';
      throw StateError('$code (${response.statusCode})');
    }
    return decoded;
  }

  void _applySession(Map<String, dynamic> data) {
    final id = data['session_id'];
    final live = data['live_view_url'];
    final current = data['url'];
    if (id is! String || live is! String ||
        !live.startsWith('https://live.browser.run/')) {
      throw StateError('El servidor no entregó una sesión Live View válida.');
    }
    setState(() {
      _sessionId = id;
      _liveViewUrl = live;
      _currentUrl = current is String ? current : _url.text.trim();
      _state = data['state'] is String ? data['state'] as String : 'active';
    });
  }

  Future<void> _start() async {
    if (_busy) return;
    final task = _task.text.trim();
    if (task.isEmpty) {
      setState(() => _error = 'Describe qué necesitas hacer en este sitio.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final data = await _request('/v1/browser/sessions',
          method: 'POST',
          body: {
            'url': _url.text.trim(),
            'mode': _mode,
            'task_scope': task,
          });
      _applySession(data);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeMode(String mode) async {
    final id = _sessionId;
    if (id == null || _busy || mode == _mode) return;
    setState(() { _busy = true; _error = null; });
    try {
      final data = await _request('/v1/browser/sessions/$id/mode',
          method: 'POST', body: {'mode': mode});
      final confirmed = data['mode'];
      if (confirmed != mode) throw StateError('El servidor no confirmó el cambio de modo.');
      if (mounted) setState(() => _mode = mode);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    final id = _sessionId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      _applySession(await _request('/v1/browser/sessions/$id'));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _navigate() async {
    final id = _sessionId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      _applySession(await _request('/v1/browser/sessions/$id/navigate',
          method: 'POST', body: {'url': _url.text.trim()}));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openLiveView() async {
    final value = _liveViewUrl;
    if (value == null) return;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host != 'live.browser.run') {
      setState(() => _error = 'El enlace Live View no es válido.');
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      setState(() => _error = 'No se pudo abrir Live View en el navegador.');
    }
  }

  Future<void> _nextStep() async {
    final id = _sessionId;
    if (id == null || _busy || _mode != 'do_it_for_me') return;
    setState(() { _busy = true; _error = null; _stepMessage = null; });
    try {
      final data = await _request('/v1/browser/sessions/$id/step', method: 'POST');
      final status = data['status'];
      final message = status == 'needs_user_input'
          ? data['question']
          : status == 'review_required'
              ? data['reason']
              : status == 'step_executed'
                  ? 'Sara completó un paso seguro. Revisa el navegador antes de continuar.'
                  : 'Sara no realizó cambios.';
      if (mounted) setState(() => _stepMessage = message is String ? message : 'Revisa el navegador.');
      if (status == 'step_executed' && mounted) {
        final result = data['result'];
        if (result is Map<String, dynamic> && result['live_view_url'] is String) {
          _liveViewUrl = result['live_view_url'] as String;
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifySignup() async {
    final id = _sessionId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _error = null; _stepMessage = null; });
    try {
      final data = await _request('/v1/browser/sessions/$id/verify-signup',
          method: 'POST', body: {'provider': _signupProvider});
      if (data['status'] != 'verified' ||
          data['completion_id'] is! String ||
          data['origin'] is! String ||
          data['label'] is! String) {
        if (mounted) {
          setState(() => _stepMessage =
              '$_signupProviderLabel todavía no muestra una señal verificable de cuenta creada. Revisa Live View y completa cualquier paso pendiente.');
        }
        return;
      }
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Inicia sesión para continuar.');
      final saved = await showSaraVerifiedSignupSaveDialog(
        context,
        uid: user.uid,
        completionId: data['completion_id'] as String,
        label: data['label'] as String,
        origin: data['origin'] as String,
      );
      if (mounted && saved == true) {
        setState(() => _stepMessage = 'Credenciales guardadas en la bóveda cifrada.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final id = _sessionId;
    if (id == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _request('/v1/browser/sessions/$id/close', method: 'POST');
      if (mounted) {
        setState(() {
          _sessionId = null;
          _liveViewUrl = null;
          _currentUrl = null;
          _state = 'closed';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _sessionId != null && _state == 'active';
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Sara puede abrir un sitio en un navegador remoto. Tú puedes verlo y tomar el control desde Live View.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Dirección HTTPS del sitio',
              hintText: 'https://example.com',
              prefixIcon: Icon(Icons.language),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _task,
            minLines: 2,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Tarea que quieres realizar',
              hintText: 'Ej. Ayúdame a crear una cuenta',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'guide', label: Text('Guíame'), icon: Icon(Icons.assistant)),
              ButtonSegment(value: 'do_it_for_me', label: Text('Hazlo por mí'), icon: Icon(Icons.auto_awesome)),
            ],
            selected: {_mode},
            onSelectionChanged: _busy
                ? null
                : (values) {
                    if (active) {
                      _changeMode(values.first);
                    } else {
                      setState(() => _mode = values.first);
                    }
                  },
          ),
          const SizedBox(height: 8),
          const Text(
            'El modo se aplica al iniciar la sesión. Los envíos sensibles y las verificaciones de seguridad siguen requiriendo tu intervención.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 16),
          if (!active)
            FilledButton.icon(
              onPressed: _busy ? null : _start,
              icon: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.open_in_browser),
              label: const Text('Iniciar navegador de Sara'),
            )
          else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.public),
                title: Text(_currentUrl ?? 'Sesión activa'),
                subtitle: Text('Tarea: ${_task.text.trim()}'),
                trailing: const Icon(Icons.circle, color: Colors.green, size: 12),
              ),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : _openLiveView,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Ver y controlar navegador'),
            ),
            if (_mode == 'do_it_for_me')
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _nextStep,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Sara: siguiente paso'),
              ),
            DropdownButtonFormField<String>(
              value: _signupProvider,
              decoration: const InputDecoration(
                labelText: 'Proveedor de la cuenta',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'google', child: Text('Google / Gmail')),
                DropdownMenuItem(value: 'microsoft', child: Text('Microsoft / Outlook')),
                DropdownMenuItem(value: 'yahoo', child: Text('Yahoo Mail')),
                DropdownMenuItem(value: 'apple', child: Text('Apple Account / iCloud')),
                DropdownMenuItem(value: 'proton', child: Text('Proton Mail')),
                DropdownMenuItem(value: 'zoho', child: Text('Zoho Mail')),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => _signupProvider = value);
                    },
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _verifySignup,
              icon: const Icon(Icons.verified_user_outlined),
              label: Text('Verificar cuenta $_signupProviderLabel creada'),
            ),
            if (_stepMessage != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_stepMessage!),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar sesión'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _navigate,
              icon: const Icon(Icons.navigation),
              label: const Text('Ir a otra dirección permitida'),
            ),
            TextButton.icon(
              onPressed: _busy ? null : _close,
              icon: const Icon(Icons.close),
              label: const Text('Cerrar sesión'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
