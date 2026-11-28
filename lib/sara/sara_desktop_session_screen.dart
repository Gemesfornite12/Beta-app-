import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Live View for the persistent Freestyle/Playwright session created by Sara.
/// The screen always controls the existing session_id; it never creates a new browser.
class SaraDesktopSessionScreen extends StatefulWidget {
  const SaraDesktopSessionScreen({
    super.key,
    required this.uid,
    required this.sessionId,
    required this.targetUrl,
    this.baseUri,
    this.client,
    this.tokenProvider,
    this.autoStartLiveView = true,
  });

  final String uid;
  final String sessionId;
  final String targetUrl;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final bool autoStartLiveView;

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

  @override
  State<SaraDesktopSessionScreen> createState() =>
      _SaraDesktopSessionScreenState();
}

class _SaraDesktopSessionScreenState extends State<SaraDesktopSessionScreen> {
  late final Uri _baseUri =
      widget.baseUri ?? Uri.parse(SaraDesktopSessionScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final TextEditingController _textController = TextEditingController();
  Timer? _refreshTimer;
  bool _capturingScreenshot = false;
  Uint8List? _screenshot;
  String? _status;
  String? _error;
  bool _loading = false;
  bool _manualControl = false;
  bool _sendingInput = false;
  bool _resuming = false;
  bool _analyzing = false;
  String? _visualAnalysis;
  Future<void> _inputQueue = Future<void>.value();
  final Map<int, Offset> _activePointers = <int, Offset>{};
  Timer? _longPressTimer;
  bool _gestureMoved = false;
  bool _longPressActive = false;
  bool _pinchActive = false;
  Offset? _lastPointerPosition;
  DateTime _lastPointerSentAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    if (widget.autoStartLiveView) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _connectLiveView());
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _longPressTimer?.cancel();
    _textController.dispose();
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
      throw StateError('Inicia sesión para controlar la sesión de Sara.');
    }
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) {
      throw StateError('No se pudo validar tu sesión.');
    }
    return value;
  }

  void _validateStagingHost() {
    final stagingHost =
        Uri.parse(SaraDesktopSessionScreen.stagingApiBaseUrl).host;
    if (_baseUri.scheme != 'https' ||
        _baseUri.host != stagingHost ||
        _baseUri.userInfo.isNotEmpty ||
        _baseUri.hasQuery ||
        _baseUri.hasFragment) {
      throw StateError('Esta función solo está habilitada en Sara Staging.');
    }
  }

  Future<Map<String, dynamic>> _request(
    String action, {
    Map<String, dynamic> extra = const {},
  }) async {
    _validateStagingHost();
    final token = await _token();
    final response = await _client
        .post(
          _baseUri.resolve('/v1/browser/playwright/session'),
          headers: {
            'accept': 'application/json',
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'action': action,
            'session_id': widget.sessionId,
            ...extra,
          }),
        )
        .timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Sara devolvió una respuesta inválida.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300 ||
        decoded['error'] is String) {
      final code = decoded['error'] is String
          ? decoded['error'] as String
          : 'playwright_liveview_request_failed';
      throw StateError('Sara respondió: $code (${response.statusCode}).');
    }
    if (decoded['session_id'] != widget.sessionId) {
      throw StateError('El servidor no confirmó la misma sesión de navegador.');
    }
    return decoded;
  }

  Future<void> _captureScreenshot() async {
    if (!_manualControl || _capturingScreenshot) return;
    _capturingScreenshot = true;
    try {
      _validateStagingHost();
      final token = await _token();
      final response = await _client.post(
        _baseUri.resolve('/v1/browser/playwright/session'),
        headers: {'accept': 'image/png', 'content-type': 'application/json', 'authorization': 'Bearer $token'},
        body: jsonEncode({'action': 'screenshot', 'session_id': widget.sessionId}),
      ).timeout(const Duration(seconds: 20));
      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      if (response.headers['x-sara-session-id'] != widget.sessionId) {
        throw StateError('El servidor no confirmó la misma sesión para la captura Live View.');
      }
      if (response.statusCode != 200 || !contentType.startsWith('image/png')) {
        String code = 'playwright_screenshot_failed';
        try { final decoded = jsonDecode(response.body); if (decoded is Map && decoded['error'] is String) code = decoded['error'] as String; } catch (_) {}
        throw StateError('No se pudo actualizar Live View: $code (${response.statusCode}).');
      }
      if (response.bodyBytes.length < 8 || response.bodyBytes.length > 2000000) throw StateError('Tamaño de captura Live View inválido.');
      if (mounted && _manualControl) setState(() { _screenshot = Uint8List.fromList(response.bodyBytes); _error = null; _status = 'Live View activo · control manual'; });
    } catch (error) {
      if (mounted && _manualControl) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally { _capturingScreenshot = false; }
  }

  void _startScreenshotPolling() {
    _refreshTimer?.cancel();
    _captureScreenshot();
    _refreshTimer = Timer.periodic(const Duration(milliseconds: 900), (_) => _captureScreenshot());
  }

  Future<void> _connectLiveView() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _status = 'Conectando con la sesión Freestyle existente…';
    });
    try {
      final current = await _request('status');
      final state = current['state'];
      if (state == 'ai') {
        await _request('manual_start');
      } else if (state != 'human') {
        throw StateError('El servidor devolvió un estado de sesión desconocido.');
      }
      if (!mounted) return;
      setState(() {
        _manualControl = true;
        _screenshot = null;
        _status = 'Abriendo transmisión Live View · control humano · Sara está pausada';
      });
      _startScreenshotPolling();
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendInput(Map<String, dynamic> input) {
    if (!_manualControl) return Future<void>.value();
    _inputQueue = _inputQueue.catchError((Object _) {}).then((_) async {
      if (!mounted || !_manualControl) return;
      setState(() { _sendingInput = true; _error = null; });
      try {
        await _request('manual_input', extra: {'input': input});
      } catch (error) {
        if (mounted) {
          setState(() => _error =
              error.toString().replaceFirst('Bad state: ', ''));
        }
      } finally {
        if (mounted) setState(() => _sendingInput = false);
      }
    });
    return _inputQueue;
  }

  Map<String, double> _screenPoint(Offset point, Size size) => {
        'x': (point.dx / size.width * 1440).clamp(0.0, 1440.0).toDouble(),
        'y': (point.dy / size.height * 900).clamp(0.0, 900.0).toDouble(),
      };

  List<Map<String, double>> _touchPoints(Size size) =>
      _activePointers.values.take(2).map((point) => _screenPoint(point, size)).toList();

  bool _allowPointerUpdate() {
    final now = DateTime.now();
    if (now.difference(_lastPointerSentAt).inMilliseconds < 24) return false;
    _lastPointerSentAt = now;
    return true;
  }

  void _handlePointerDown(int pointer, Offset position, Size size) {
    _activePointers[pointer] = position;
    _lastPointerPosition = position;
    if (_activePointers.length == 1) {
      _gestureMoved = false;
      _longPressActive = false;
      _pinchActive = false;
      _longPressTimer?.cancel();
      _longPressTimer = Timer(const Duration(milliseconds: 480), () {
        if (!mounted || _activePointers.length != 1 || _gestureMoved || _pinchActive) return;
        final current = _activePointers.values.first;
        _longPressActive = true;
        _sendInput({'type': 'mouse_down', ..._screenPoint(current, size), 'button': 'left'});
      });
    } else if (_activePointers.length == 2) {
      _longPressTimer?.cancel();
      if (_longPressActive && _lastPointerPosition != null) {
        _sendInput({'type': 'mouse_up', ..._screenPoint(_lastPointerPosition!, size), 'button': 'left'});
      }
      _longPressActive = false;
      _gestureMoved = true;
      _pinchActive = true;
      _sendInput({'type': 'touch_start', 'points': _touchPoints(size)});
    }
  }

  void _handlePointerMove(int pointer, Offset position, Size size) {
    if (!_activePointers.containsKey(pointer)) return;
    final previous = _activePointers[pointer]!;
    _activePointers[pointer] = position;
    _lastPointerPosition = position;
    if (_pinchActive && _activePointers.length >= 2) {
      if (_allowPointerUpdate()) _sendInput({'type': 'touch_move', 'points': _touchPoints(size)});
      return;
    }
    final delta = position - previous;
    if (delta.distance < 3) return;
    _gestureMoved = true;
    _longPressTimer?.cancel();
    if (_longPressActive) {
      if (_allowPointerUpdate()) {
        _sendInput({'type': 'mouse_move', ..._screenPoint(position, size), 'button': 'left'});
      }
    } else if (_allowPointerUpdate()) {
      _sendInput({
        'type': 'wheel',
        'deltaX': (-delta.dx * 4).clamp(-2000.0, 2000.0),
        'deltaY': (-delta.dy * 4).clamp(-2000.0, 2000.0),
      });
    }
  }

  void _handlePointerUp(int pointer, Offset position, Size size) {
    if (!_activePointers.containsKey(pointer)) return;
    _longPressTimer?.cancel();
    if (_pinchActive) {
      _sendInput({'type': 'touch_end', 'points': <Map<String, double>>[]});
      _pinchActive = false;
    } else if (_longPressActive) {
      _sendInput({'type': 'mouse_up', ..._screenPoint(position, size), 'button': 'left'});
    } else if (!_gestureMoved) {
      _sendInput({'type': 'mouse', ..._screenPoint(position, size), 'button': 'left'});
    }
    _activePointers.remove(pointer);
    _lastPointerPosition = _activePointers.isEmpty ? null : _activePointers.values.first;
    if (_activePointers.isEmpty) {
      _longPressActive = false;
      _gestureMoved = false;
    }
  }

  Future<void> _sendText() async {
    final value = _textController.text;
    if (value.isEmpty) return;
    await _sendInput({'type': 'text', 'text': value});
    if (mounted && _error == null) _textController.clear();
  }


  Future<void> _analyzeCurrentPage() async {
    if (_analyzing || _loading || _resuming) return;
    setState(() {
      _analyzing = true;
      _error = null;
      _visualAnalysis = null;
      _status = 'Sara está capturando y analizando la página actual…';
    });
    try {
      _validateStagingHost();
      final token = await _token();
      final response = await _client.post(
        _baseUri.resolve('/v1/browser/e2b/session/visual-analyze'),
        headers: {
          'accept': 'application/json',
          'content-type': 'application/json',
          'authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'session_id': widget.sessionId,
          'url': widget.targetUrl,
        }),
      ).timeout(const Duration(seconds: 120));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> ||
          response.statusCode < 200 ||
          response.statusCode >= 300 ||
          decoded['visual_analysis'] != true ||
          decoded['session_id'] != widget.sessionId ||
          decoded['url'] != widget.targetUrl ||
          decoded['analysis'] is! String ||
          (decoded['analysis'] as String).trim().isEmpty) {
        throw StateError('Sara no confirmó el análisis visual de esta sesión y página.');
      }
      if (mounted) {
        setState(() {
          _visualAnalysis = decoded['analysis'] as String;
          _status = 'Análisis visual completado · imagen no almacenada';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'No se pudo analizar la página actual.';
          _error = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  Future<void> _resumeSara() async {
    if (!_manualControl || _resuming) return;
    setState(() {
      _resuming = true;
      _error = null;
      _status = 'Comprobando que ya no haya credenciales ni verificaciones…';
    });
    try {
      await _inputQueue;
      await _request('manual_resume');
      _refreshTimer?.cancel();
      _refreshTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _manualControl = false;
        _screenshot = null;
        _status = 'Control devuelto a Sara en la misma sesión de Chromium.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = 'Sara sigue pausada. Completa la verificación manual si falta.';
          _error = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _resuming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Live View')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.desktop_windows_outlined),
              title: const Text('Freestyle · Chromium · Playwright'),
              subtitle: Text('Sesión: ${widget.sessionId}'),
            ),
            Text(
              widget.targetUrl,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),

            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('sara-analyze-current-page'),
              onPressed: (_loading || _resuming || _analyzing)
                  ? null
                  : _analyzeCurrentPage,
              icon: _analyzing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.visibility_outlined),
              label: Text(
                _analyzing
                    ? 'Analizando lo que ve Sara…'
                    : 'Analizar visualmente esta página',
              ),
            ),
            if (_visualAnalysis != null) ...[
              const SizedBox(height: 16),
              const Text(
                'Lo que Sara ve',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              SelectableText(
                _visualAnalysis!,
                key: const ValueKey('sara-visual-analysis-result'),
              ),
            ],
            const SizedBox(height: 10),
            if (_status != null)
              Text(_status!, key: const ValueKey('sara-desktop-status')),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                key: const ValueKey('sara-desktop-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if (_screenshot != null && _manualControl)
              LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, constraints.maxWidth * 9 / 16);
                  return Listener(
                    key: const ValueKey('sara-playwright-live-view'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (event) => _handlePointerDown(event.pointer, event.localPosition, size),
                    onPointerMove: (event) => _handlePointerMove(event.pointer, event.localPosition, size),
                    onPointerUp: (event) => _handlePointerUp(event.pointer, event.localPosition, size),
                    onPointerCancel: (event) => _handlePointerUp(event.pointer, event.localPosition, size),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Image.memory(
                          _screenshot!,
                          key: const ValueKey('sara-playwright-live-screenshot'),
                          fit: BoxFit.fill,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  );
                },
              )
            else if (_manualControl)
              const AspectRatio(
                aspectRatio: 16 / 9,
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_manualControl) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('sara-playwright-manual-text'),
                      controller: _textController,
                      enabled: !_sendingInput,
                      decoration: const InputDecoration(
                        labelText: 'Escribir en la página',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _sendText(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const ValueKey('sara-playwright-send-text'),
                    onPressed: _sendingInput ? null : _sendText,
                    icon: const Icon(Icons.send),
                    tooltip: 'Enviar texto al navegador',
                  ),
                  IconButton(
                    key: const ValueKey('sara-playwright-press-enter'),
                    onPressed: _sendingInput
                        ? null
                        : () => _sendInput({'type': 'key', 'key': 'Enter'}),
                    icon: const Icon(Icons.keyboard_return),
                    tooltip: 'Presionar Enter',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('sara-playwright-resume-sara'),
                onPressed: _resuming ? null : _resumeSara,
                icon: _resuming
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow),
                label: Text(_resuming
                    ? 'Comprobando…'
                    : 'Listo, Sara, retoma el control'),
              ),
            ] else ...[
              const Text(
                'El navegador sigue siendo la misma sesión. Al abrir Live View, Sara se pausa antes de habilitar el control manual.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('sara-playwright-reconnect'),
                onPressed: _loading ? null : _connectLiveView,
                icon: const Icon(Icons.refresh),
                label: const Text('Conectar / reconectar Live View'),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Introduce credenciales y códigos solo aquí, directamente en el navegador. No los escribas en el chat. Sara no puede operar mientras el control manual está activo. Si hay CAPTCHA o una verificación pendiente, la reanudación será rechazada.',
            ),
          ],
        ),
      ),
    );
  }
}
