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
  StreamSubscription<List<int>>? _streamSubscription;
  final List<int> _streamBuffer = <int>[];
  Uint8List? _screenshot;
  String? _status;
  String? _error;
  bool _loading = false;
  bool _manualControl = false;
  bool _refreshing = false;
  bool _sendingInput = false;
  bool _resuming = false;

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
    _streamSubscription?.cancel();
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

  Future<Uint8List> _fetchScreenshot() async {
    _validateStagingHost();
    final token = await _token();
    final response = await _client
        .post(
          _baseUri.resolve('/v1/browser/playwright/session'),
          headers: {
            'accept': 'image/png',
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'action': 'screenshot',
            'session_id': widget.sessionId,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 ||
        !(response.headers['content-type'] ?? '').toLowerCase().startsWith('image/png') ||
        response.bodyBytes.length < 8) {
      String code = 'playwright_screenshot_failed';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['error'] is String) {
          code = decoded['error'] as String;
        }
      } catch (_) {
        // Keep the generic error when the server did not return JSON.
      }
      throw StateError('No se pudo actualizar Live View: $code.');
    }
    return response.bodyBytes;
  }


  Future<void> _startMjpegStream() async {
    _validateStagingHost();
    final token = await _token();
    final request = http.Request(
      'POST',
      _baseUri.resolve('/v1/browser/playwright/session'),
    );
    request.headers.addAll({
      'accept': 'multipart/x-mixed-replace',
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    });
    request.body = jsonEncode({
      'action': 'stream',
      'session_id': widget.sessionId,
    });
    final response = await _client.send(request).timeout(const Duration(seconds: 25));
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    if (response.statusCode != 200 ||
        !contentType.startsWith('multipart/x-mixed-replace')) {
      final bytes = await response.stream.toBytes();
      String code = 'playwright_stream_failed';
      try {
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map && decoded['error'] is String) {
          code = decoded['error'] as String;
        }
      } catch (_) {}
      throw StateError('No se pudo iniciar Live View: $code (\${response.statusCode}).');
    }
    _streamBuffer.clear();
    _streamSubscription = response.stream.listen(
      _handleMjpegChunk,
      onError: (Object error) {
        if (mounted) setState(() => _error = 'Transmisión Live View interrumpida.');
      },
      onDone: () {
        if (mounted && _manualControl) {
          setState(() => _status = 'Live View desconectado · Sara continúa pausada');
        }
      },
      cancelOnError: true,
    );
    if (mounted) setState(() => _status = 'Live View continuo activo · control manual');
  }

  int _findBytes(List<int> data, List<int> pattern, [int start = 0]) {
    if (pattern.isEmpty || data.length < pattern.length) return -1;
    for (var i = start; i <= data.length - pattern.length; i++) {
      var matched = true;
      for (var j = 0; j < pattern.length; j++) {
        if (data[i + j] != pattern[j]) {
          matched = false;
          break;
        }
      }
      if (matched) return i;
    }
    return -1;
  }

  void _handleMjpegChunk(List<int> chunk) {
    _streamBuffer.addAll(chunk);
    const boundary = <int>[45, 45, 102, 114, 97, 109, 101, 13, 10];
    const headerEnd = <int>[13, 10, 13, 10];
    const crlf = <int>[13, 10];
    while (true) {
      final start = _findBytes(_streamBuffer, boundary);
      if (start < 0) {
        if (_streamBuffer.length > 16) {
          _streamBuffer.removeRange(0, _streamBuffer.length - 16);
        }
        return;
      }
      if (start > 0) _streamBuffer.removeRange(0, start);
      final end = _findBytes(_streamBuffer, headerEnd, boundary.length);
      if (end < 0) return;
      final headers = ascii.decode(_streamBuffer.sublist(boundary.length, end), allowInvalid: true);
      final lengthMatch = RegExp(r'content-length:\s*(\d+)', caseSensitive: false).firstMatch(headers);
      if (lengthMatch == null) {
        _streamBuffer.removeRange(0, end + headerEnd.length);
        continue;
      }
      final length = int.tryParse(lengthMatch.group(1)!) ?? 0;
      if (length < 8 || length > 2000000) {
        _streamBuffer.clear();
        if (mounted) setState(() => _error = 'Tamaño de frame Live View inválido.');
        return;
      }
      final frameStart = end + headerEnd.length;
      final frameEnd = frameStart + length;
      if (_streamBuffer.length < frameEnd + crlf.length) return;
      final frame = Uint8List.fromList(_streamBuffer.sublist(frameStart, frameEnd));
      _streamBuffer.removeRange(0, frameEnd + crlf.length);
      if (mounted) setState(() => _screenshot = frame);
    }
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
      await _startMjpegStream();
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshScreenshot() async {
    if (!mounted || !_manualControl || _refreshing) return;
    _refreshing = true;
    try {
      final image = await _fetchScreenshot();
      if (mounted) setState(() => _screenshot = image);
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _sendInput(Map<String, dynamic> input) async {
    if (!_manualControl || _sendingInput) return;
    setState(() {
      _sendingInput = true;
      _error = null;
    });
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
  }

  Future<void> _sendText() async {
    final value = _textController.text;
    if (value.isEmpty) return;
    await _sendInput({'type': 'text', 'text': value});
    if (mounted && _error == null) _textController.clear();
  }

  Future<void> _resumeSara() async {
    if (!_manualControl || _resuming) return;
    setState(() {
      _resuming = true;
      _error = null;
      _status = 'Comprobando que ya no haya credenciales ni verificaciones…';
    });
    try {
      await _request('manual_resume');
      _refreshTimer?.cancel();
      await _streamSubscription?.cancel();
      _streamSubscription = null;
      _streamBuffer.clear();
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
                  return GestureDetector(
                    key: const ValueKey('sara-playwright-live-view'),
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      final width = constraints.maxWidth;
                      final height = width * 9 / 16;
                      final x = (details.localPosition.dx / width * 1440)
                          .clamp(0.0, 1440.0);
                      final y = (details.localPosition.dy / height * 900)
                          .clamp(0.0, 900.0);
                      _sendInput({
                        'type': 'mouse',
                        'x': x,
                        'y': y,
                        'button': 'left',
                      });
                    },
                    onVerticalDragUpdate: (details) {
                      _sendInput({
                        'type': 'wheel',
                        'deltaX': 0,
                        'deltaY': (-details.delta.dy * 4).clamp(-2000.0, 2000.0),
                      });
                    },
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
