import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

/// Live View for the persistent InstaBox Firefox/Playwright session created by Sara.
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
  static const String liveAudioAction = 'audio';
  static const String liveAudioMimeType = 'audio/mpeg';

  @visibleForTesting
  static bool acceptsLiveFrameResponse(
    int statusCode,
    String? contentType, {
    String? responseSessionId,
    String? expectedSessionId,
    required Uint8List bytes,
  }) =>
      statusCode == 200 &&
      (contentType ?? '').toLowerCase().startsWith('image/png') &&
      responseSessionId != null &&
      expectedSessionId != null &&
      responseSessionId == expectedSessionId &&
      bytes.length >= 8 &&
      bytes.length <= 2 * 1024 * 1024 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0d &&
      bytes[5] == 0x0a &&
      bytes[6] == 0x1a &&
      bytes[7] == 0x0a;

  @visibleForTesting
  static bool acceptsLiveAudioResponse(
    int statusCode,
    String? contentType, {
    String? responseSessionId,
    String? expectedSessionId,
  }) =>
      statusCode == 200 &&
      (contentType ?? '').toLowerCase().startsWith(liveAudioMimeType) &&
      responseSessionId != null &&
      expectedSessionId != null &&
      responseSessionId == expectedSessionId;

  @override
  State<SaraDesktopSessionScreen> createState() =>
      _SaraDesktopSessionScreenState();
}

class _SaraDesktopSessionScreenState extends State<SaraDesktopSessionScreen> {
  late final Uri _baseUri =
      widget.baseUri ?? Uri.parse(SaraDesktopSessionScreen.stagingApiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final TextEditingController _textController = TextEditingController();
  final FocusNode _keyboardFocusNode = FocusNode();
  bool _remoteShift = false;
  Future<void> _inputTail = Future<void>.value();
  String? _status;
  String? _error;
  bool _loading = false;
  bool _manualControl = false;
  bool _resuming = false;
  AudioPlayer? _audioPlayer;
  bool _audioEnabled = false;
  bool _audioBusy = false;
  String? _audioMessage;
  Uint8List? _frameBytes;
  Timer? _frameTimer;
  bool _frameRequestInFlight = false;
  bool _pointerIsDown = false;
  Offset? _lastRemotePoint;

  @override
  void initState() {
    super.initState();
    if (widget.autoStartLiveView) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _connectLiveView());
    }
  }

  @override
  void dispose() {
    _audioPlayer?.dispose();
    _frameTimer?.cancel();
    if (widget.client == null) _client.close();
    _textController.dispose();
    _keyboardFocusNode.dispose();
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
        .timeout(const Duration(seconds: 45));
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
    // The authenticated Worker authorizes each input against the owner-bound
    // session before forwarding it. Some Staging Worker versions echo the
    // remote browser ID; an explicit accepted=true is the input acknowledgement.
    if (decoded['session_id'] != widget.sessionId &&
        !(action == 'manual_input' && decoded['accepted'] == true)) {
      throw StateError('El servidor no confirmó la misma sesión de navegador.');
    }
    return decoded;
  }

  Future<void> _refreshFrame() async {
    if (!_manualControl || _resuming || _frameRequestInFlight) return;
    _frameRequestInFlight = true;
    try {
      _validateStagingHost();
      final token = await _token();
      final request = http.Request(
        'POST',
        _baseUri.resolve('/v1/browser/playwright/session'),
      );
      request.headers.addAll({
        'accept': 'image/png',
        'content-type': 'application/json',
        'authorization': 'Bearer $token',
      });
      request.body = jsonEncode({
        'action': 'screenshot',
        'session_id': widget.sessionId,
      });
      final response = await _client.send(request)
          .timeout(const Duration(seconds: 12));
      final bytes = await response.stream.toBytes();
      if (!SaraDesktopSessionScreen.acceptsLiveFrameResponse(
        response.statusCode,
        response.headers['content-type'],
        responseSessionId: response.headers['x-sara-session-id'],
        expectedSessionId: widget.sessionId,
        bytes: bytes,
      )) {
        String code = 'playwright_frame_invalid';
        try {
          final decoded = jsonDecode(utf8.decode(bytes));
          if (decoded is Map && decoded['error'] is String) {
            code = decoded['error'] as String;
          }
        } catch (_) {}
        throw StateError('No se pudo actualizar Live View: $code (${response.statusCode}).');
      }
      if (!mounted || !_manualControl || _resuming) return;
      setState(() {
        _frameBytes = Uint8List.fromList(bytes);
        _error = null;
      });
    } catch (error) {
      if (mounted && _manualControl && !_resuming) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      _frameRequestInFlight = false;
    }
  }

  void _startFramePolling() {
    _frameTimer?.cancel();
    _frameBytes = null;
    unawaited(_refreshFrame());
    _frameTimer = Timer.periodic(const Duration(milliseconds: 800), (_) {
      unawaited(_refreshFrame());
    });
  }

  Offset? _remotePoint(Offset local, Size bounds) {
    if (bounds.width <= 0 || bounds.height <= 0) return null;
    final scaleX = bounds.width / 1440;
    final scaleY = bounds.height / 900;
    final scale = scaleX < scaleY ? scaleX : scaleY;
    final imageWidth = 1440 * scale;
    final imageHeight = 900 * scale;
    final left = (bounds.width - imageWidth) / 2;
    final top = (bounds.height - imageHeight) / 2;
    final x = (local.dx - left) / scale;
    final y = (local.dy - top) / scale;
    if (x < 0 || x > 1440 || y < 0 || y > 900) return null;
    return Offset(x, y);
  }

  void _sendMouse(String type, Offset local, Size bounds) {
    final point = _remotePoint(local, bounds);
    if (point == null) return;
    _lastRemotePoint = point;
    unawaited(_sendInput({
      'type': type,
      'x': point.dx,
      'y': point.dy,
      'button': 'left',
    }));
  }

  Widget _buildFrameViewer() {
    final bytes = _frameBytes;
    if (bytes == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(builder: (context, constraints) {
      final bounds = Size(constraints.maxWidth, constraints.maxHeight);
      return Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            unawaited(_sendInput({
              'type': 'wheel',
              'deltaX': event.scrollDelta.dx,
              'deltaY': event.scrollDelta.dy,
            }));
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (event) {
            _pointerIsDown = true;
            _sendMouse('mouse_down', event.localPosition, bounds);
          },
          onTapUp: (event) {
            if (_pointerIsDown) {
              _sendMouse('mouse_up', event.localPosition, bounds);
              _pointerIsDown = false;
            }
          },
          onTapCancel: () {
            final point = _lastRemotePoint;
            if (_pointerIsDown && point != null) {
              unawaited(_sendInput({'type': 'mouse_up', 'x': point.dx, 'y': point.dy, 'button': 'left'}));
            }
            _pointerIsDown = false;
          },
          onPanStart: (event) {
            if (!_pointerIsDown) {
              _pointerIsDown = true;
              _sendMouse('mouse_down', event.localPosition, bounds);
            }
          },
          onPanUpdate: (event) => _sendMouse('mouse_move', event.localPosition, bounds),
          onPanEnd: (_) {
            final point = _lastRemotePoint;
            if (_pointerIsDown && point != null) {
              unawaited(_sendInput({'type': 'mouse_up', 'x': point.dx, 'y': point.dy, 'button': 'left'}));
            }
            _pointerIsDown = false;
          },
          child: Center(
            child: Image.memory(
              bytes,
              key: const ValueKey('sara-playwright-live-frame'),
              fit: BoxFit.contain,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
            ),
          ),
        ),
      );
    });
  }

  Future<void> _connectLiveView() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _status = 'Conectando con la sesión Firefox existente…';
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
        _status = 'Live View segura · sesión Firefox pausada para control manual';
      });
      _startFramePolling();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<StreamAudioResponse> _openLiveAudioStream() async {
    _validateStagingHost();
    final token = await _token();
    final request = http.Request(
      'POST',
      _baseUri.resolve('/v1/browser/playwright/session'),
    );
    request.headers.addAll({
      'accept': SaraDesktopSessionScreen.liveAudioMimeType,
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    });
    request.body = jsonEncode({
      'action': SaraDesktopSessionScreen.liveAudioAction,
      'session_id': widget.sessionId,
    });
    final response = await _client.send(request).timeout(const Duration(seconds: 25));
    final contentType = response.headers['content-type'];
    if (!SaraDesktopSessionScreen.acceptsLiveAudioResponse(
      response.statusCode,
      contentType,
      responseSessionId: response.headers['x-sara-session-id'],
      expectedSessionId: widget.sessionId,
    )) {
      if (response.statusCode == 200 &&
          (contentType ?? '').toLowerCase().startsWith(
            SaraDesktopSessionScreen.liveAudioMimeType,
          )) {
        await response.stream.listen(null).cancel();
        throw StateError('La sesión del audio no coincide con Live View.');
      }
      final bytes = await response.stream.toBytes();
      String code = 'playwright_audio_stream_failed';
      try {
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map && decoded['error'] is String) {
          code = decoded['error'] as String;
        }
      } catch (_) {}
      throw StateError(
        'No se pudo iniciar el audio Live View: $code (${response.statusCode}).',
      );
    }
    // The Staging Worker resolves session_id through the authenticated owner's
    // registry and confirms the same session with x-sara-session-id.
    // ignore: experimental_member_use
    return StreamAudioResponse(
      rangeRequestsSupported: false,
      sourceLength: null,
      contentLength: null,
      offset: null,
      stream: response.stream,
      contentType: SaraDesktopSessionScreen.liveAudioMimeType,
    );
  }

  Future<void> _toggleLiveAudio() async {
    if (_audioBusy) return;
    if (_audioEnabled) {
      setState(() {
        _audioBusy = true;
        _audioMessage = null;
      });
      try {
        await _audioPlayer?.stop();
        await _audioPlayer?.dispose();
        _audioPlayer = null;
        if (mounted) setState(() => _audioEnabled = false);
      } catch (error) {
        if (mounted) setState(() => _audioMessage = 'No se pudo detener el audio.');
      } finally {
        if (mounted) setState(() => _audioBusy = false);
      }
      return;
    }
    setState(() {
      _audioBusy = true;
      _audioMessage = null;
    });
    final player = AudioPlayer();
    try {
      await player.setAudioSource(
        _WorkerLiveAudioSource(_openLiveAudioStream),
        preload: false,
      );
      if (!mounted) {
        await player.dispose();
        return;
      }
      final playbackReady = player.processingStateStream
          .firstWhere((state) => state == ProcessingState.ready)
          .timeout(const Duration(seconds: 12));
      unawaited(player.play().catchError((Object error) {
        if (mounted) {
          setState(() {
            _audioEnabled = false;
            _audioMessage = 'No se pudo reproducir el audio de esta página.';
          });
        }
      }));
      await playbackReady;
      if (!mounted) {
        await player.dispose();
        return;
      }
      _audioPlayer = player;
      setState(() {
        _audioEnabled = true;
        _audioMessage = 'Audio en reproducción. Inicia o reanuda el video en la página si aún no suena.';
      });
    } catch (error) {
      await player.dispose();
      if (mounted) {
        final message = error is TimeoutException
            ? 'El stream de audio no empezó a reproducirse. Verifica que el video esté sonando en la página e inténtalo de nuevo.'
            : error.toString().replaceFirst('Bad state: ', '');
        setState(() {
          _audioEnabled = false;
          _audioMessage = message;
        });
      }
    } finally {
      if (mounted) setState(() => _audioBusy = false);
    }
  }

  Future<void> _stopLiveAudio() async {
    final player = _audioPlayer;
    _audioPlayer = null;
    if (player != null) {
      await player.stop().catchError((Object _) {});
      await player.dispose();
    }
    _audioEnabled = false;
  }

  Future<void> _sendInput(Map<String, dynamic> input) {
    if (!_manualControl || _resuming) return Future<void>.value();
    final result = _inputTail.then((_) async {
      if (!_manualControl || _resuming) return;
      try {
        await _request('manual_input', extra: {'input': input});
      } catch (error) {
        if (mounted) {
          setState(() => _error =
              error.toString().replaceFirst('Bad state: ', ''));
        }
      }
    });
    _inputTail = result.catchError((Object _) {});
    return result;
  }

  Future<void> _sendRemoteKey(String key, {List<String> modifiers = const []}) async {
    await _sendInput({
      'type': 'key',
      'key': key,
      if (modifiers.isNotEmpty) 'modifiers': modifiers,
    });
  }

  Future<void> _sendKeyboardText() async {
    if (!_manualControl || _resuming) return;
    final value = _textController.text;
    if (value.isEmpty) return;
    try {
      await _request('manual_input', extra: {
        'input': {'type': 'text', 'text': value},
      });
      if (!mounted) return;
      _textController.clear();
      setState(() => _error = null);
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Bad state: ', ''));
      }
    }
  }

  Future<void> _toggleRemoteShift() async {
    setState(() => _remoteShift = !_remoteShift);
  }

  Future<void> _resumeSara() async {
    if (!_manualControl || _resuming) return;
    setState(() {
      _resuming = true;
      _error = null;
      _status = 'Devolviendo el control a Sara en la misma sesión…';
    });
    try {
      await _inputTail;
      // Release the authenticated backend lock first. If the Worker or remote
      // Firefox cannot confirm the handoff, keep Live View running so the user
      // can retry instead of leaving a human-owned session with a dead screen.
      final resumed = await _request('manual_resume');
      if (resumed['state'] != 'ai' || resumed['same_session'] != true) {
        throw StateError('Sara no confirmó el control AI en la misma sesión.');
      }
      _frameTimer?.cancel();
      await _stopLiveAudio().catchError((Object _) {});
      _audioMessage = null;
      if (!mounted) return;
      setState(() {
        _frameBytes = null;
        _manualControl = false;
        _status = 'Sara recuperó el control de Firefox en la misma sesión.';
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

  Widget _remoteKeyButton(String label, String remoteKey, {required String key}) {
    return OutlinedButton(
      key: ValueKey(key),
      onPressed: _resuming
          ? null
          : () {
              final modifiers = <String>[];
              if (_remoteShift) modifiers.add('Shift');
              unawaited(_sendRemoteKey(remoteKey, modifiers: modifiers));
              if (_remoteShift) setState(() => _remoteShift = false);
            },
      child: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final siteHost = Uri.tryParse(widget.targetUrl)?.host ?? 'Navegador remoto';
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: const Text('Sara · InstaBox Live View'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_status != null || _error != null || _loading)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.public, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            siteHost,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ),
                        if (_manualControl)
                          const Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text('Control manual'),
                            avatar: Icon(Icons.pan_tool_alt, size: 15),
                          ),
                      ],
                    ),
                    if (_status != null)
                      Text(
                        _status!,
                        key: const ValueKey('sara-desktop-status'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (_error != null)
                      Text(
                        _error!.contains('rate_limit_exceeded')
                            ? 'Se alcanzó temporalmente el límite de solicitudes. Espera un momento antes de volver a intentar.'
                            : _error!,
                        key: const ValueKey('sara-desktop-error'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    if (_loading) const LinearProgressIndicator(),
                  ],
                ),
              ),
            if (_manualControl)
              Expanded(
                child: ClipRRect(
                  key: const ValueKey('sara-playwright-live-view'),
                  borderRadius: BorderRadius.circular(8),
                  child: ColoredBox(
                    color: const Color(0xFF111111),
                    child: SizedBox.expand(child: _buildFrameViewer()),
                  ),
                ),
              )
            else
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.desktop_windows_outlined, size: 52),
                        const SizedBox(height: 12),
                        Text(
                          'Conecta la sesión Firefox existente de $siteHost',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          key: const ValueKey('sara-playwright-reconnect'),
                          onPressed: _loading ? null : _connectLiveView,
                          icon: const Icon(Icons.open_in_browser),
                          label: const Text('Abrir Live View'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_manualControl)
              Container(
                key: const ValueKey('sara-playwright-control-overlay'),
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(8, 5, 8, 8),
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.18),
                      blurRadius: 14,
                      offset: const Offset(0, 3),
                    ),
                  ],
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('sara-playwright-manual-text'),
                            controller: _textController,
                            focusNode: _keyboardFocusNode,
                            enabled: !_resuming,
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.done,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Escribir en Firefox',
                              border: OutlineInputBorder(),
                            ),
                            onSubmitted: (_) => _sendKeyboardText(),
                          ),
                        ),
                        const SizedBox(width: 5),
                        IconButton.filled(
                          key: const ValueKey('sara-playwright-open-keyboard'),
                          onPressed: _resuming ? null : () => _keyboardFocusNode.requestFocus(),
                          icon: const Icon(Icons.keyboard),
                          tooltip: 'Abrir teclado',
                        ),
                        IconButton.filled(
                          key: const ValueKey('sara-playwright-send-text'),
                          onPressed: _resuming ? null : _sendKeyboardText,
                          icon: const Icon(Icons.send),
                          tooltip: 'Enviar texto',
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _remoteKeyButton('⌫', 'Backspace', key: 'sara-key-backspace'),
                                const SizedBox(width: 4),
                                _remoteKeyButton('Tab', 'Tab', key: 'sara-key-tab'),
                                const SizedBox(width: 4),
                                OutlinedButton(
                                  key: const ValueKey('sara-key-shift'),
                                  onPressed: _resuming ? null : _toggleRemoteShift,
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: _remoteShift
                                        ? Theme.of(context).colorScheme.primaryContainer
                                        : null,
                                  ),
                                  child: const Text('Shift'),
                                ),
                                const SizedBox(width: 4),
                                _remoteKeyButton('Enter', 'Enter', key: 'sara-key-enter'),
                                const SizedBox(width: 4),
                                _remoteKeyButton('Esc', 'Escape', key: 'sara-key-escape'),
                                const SizedBox(width: 4),
                                _remoteKeyButton('←', 'ArrowLeft', key: 'sara-key-left'),
                                const SizedBox(width: 4),
                                _remoteKeyButton('↑', 'ArrowUp', key: 'sara-key-up'),
                                const SizedBox(width: 4),
                                _remoteKeyButton('↓', 'ArrowDown', key: 'sara-key-down'),
                                const SizedBox(width: 4),
                                _remoteKeyButton('→', 'ArrowRight', key: 'sara-key-right'),
                                const SizedBox(width: 4),
                                _remoteKeyButton('Del', 'Delete', key: 'sara-key-delete'),
                              ],
                            ),
                          ),
                        ),
                        if (isAndroid) ...[
                          const SizedBox(width: 4),
                          IconButton(
                            key: const ValueKey('sara-playwright-live-audio'),
                            onPressed: _audioBusy ? null : _toggleLiveAudio,
                            icon: _audioBusy
                                ? const SizedBox.square(
                                    dimension: 17,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Icon(_audioEnabled ? Icons.volume_off : Icons.volume_up),
                            tooltip: _audioEnabled ? 'Silenciar audio' : 'Activar audio',
                          ),
                        ],
                      ],
                    ),
                    if (_audioMessage != null && isAndroid)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _audioMessage!,
                          key: const ValueKey('sara-playwright-audio-status'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('sara-playwright-resume-sara'),
                        onPressed: _resuming ? null : _resumeSara,
                        icon: _resuming
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.smart_toy_outlined),
                        label: Text(_resuming
                            ? 'Devolviendo el control…'
                            : 'Continuar con Sara'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}


// ignore: experimental_member_use
class _WorkerLiveAudioSource extends StreamAudioSource {
  _WorkerLiveAudioSource(this._open);

  // ignore: experimental_member_use
  final Future<StreamAudioResponse> Function() _open;
  // ignore: experimental_member_use
  Future<StreamAudioResponse>? _response;

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) {
    if (start != null || end != null) {
      throw UnsupportedError('Live audio does not support seeking.');
    }
    return _response ??= _open();
  }
}


