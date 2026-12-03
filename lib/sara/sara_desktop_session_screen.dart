import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:metered_realtime/metered_realtime.dart';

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
    this.enableWebRtc = true,
  });

  final String uid;
  final String sessionId;
  final String targetUrl;
  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final bool autoStartLiveView;
  final bool enableWebRtc;

  static const String stagingApiBaseUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  static const String liveAudioAction = 'audio';
  static const String liveAudioMimeType = 'audio/mpeg';
  static const String meteredChannelPrefix = 'sara-liveview-';

  @visibleForTesting
  static String meteredChannelForSession(String ownerId, String sessionId) =>
      'staging/$ownerId/$meteredChannelPrefix$sessionId';

  @visibleForTesting
  static bool acceptsMeteredTokenResponse(
    Map<String, dynamic> value, {
    required String expectedChannel,
    required String expectedPeerId,
  }) {
    final token = value['token'];
    return value['channel'] == expectedChannel &&
        value['peer_id'] == expectedPeerId &&
        token is String && token.length >= 80 && token.length <= 8192;
  }

  @visibleForTesting
  static bool acceptsMeteredPublisherResponse(
    Map<String, dynamic> value, {
    required String expectedChannel,
  }) =>
      value['channel'] == expectedChannel &&
      value['browser_peer'] == 'joined' &&
      value['audio_tracks'] is int &&
      (value['audio_tracks'] as int) >= 1 &&
      value['video_tracks'] is int &&
      (value['video_tracks'] as int) >= 1;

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
  Timer? _refreshTimer;
  StreamSubscription<List<int>>? _streamSubscription;
  final List<int> _streamBuffer = <int>[];
  final Map<int, Offset> _activeTouchPoints = <int, Offset>{};
  final Map<int, Offset> _touchInitialPoints = <int, Offset>{};
  final Map<int, Offset> _touchLastPoints = <int, Offset>{};
  final Set<int> _activeMousePointers = <int>{};
  Timer? _touchMoveTimer;
  Timer? _longPressTimer;
  int? _longPressPointer;
  bool _longPressDragActive = false;
  double _pendingWheelDeltaY = 0;
  bool _multiTouchActive = false;
  bool _singleTouchMoved = false;
  bool _suppressTapAfterMulti = false;
  Future<void> _inputTail = Future<void>.value();
  Uint8List? _screenshot;
  String? _status;
  String? _error;
  bool _loading = false;
  bool _manualControl = false;
  bool _resuming = false;
  AudioPlayer? _audioPlayer;
  bool _audioEnabled = false;
  bool _meteredAudioEnabled = false;
  int _meteredAudioTrackCount = 0;
  bool _audioBusy = false;
  String? _audioMessage;
  RTCPeerConnection? _rtcPeerConnection;
  MeteredPeer? _meteredPeer;
  final List<StreamSubscription<dynamic>> _meteredSubscriptions =
      <StreamSubscription<dynamic>>[];
  final RTCVideoRenderer _rtcRenderer = RTCVideoRenderer();
  bool _rtcRendererInitialized = false;
  bool _rtcVideoReady = false;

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
    _touchMoveTimer?.cancel();
    _longPressTimer?.cancel();
    _streamSubscription?.cancel();
    _audioPlayer?.dispose();
    unawaited(_disposeWebRtc());
    _textController.dispose();
    _keyboardFocusNode.dispose();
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


  Future<void> _startMeteredStream() async {
    // The Worker verifies Firebase ownership and the existing human-controlled
    // Playwright session, then starts a separate Chromium peer in this channel.
    final started = await _request('metered_start');
    final channel = started['channel'];
    if (channel is! String ||
        channel != SaraDesktopSessionScreen.meteredChannelForSession(widget.uid, widget.sessionId) ||
        !SaraDesktopSessionScreen.acceptsMeteredPublisherResponse(
          started,
          expectedChannel: channel,
        )) {
      throw StateError('Sara no confirmó video y audio Metered para esta sesión.');
    }

    if (!_rtcRendererInitialized) {
      await _rtcRenderer.initialize();
      _rtcRendererInitialized = true;
    }
    final expectedAndroidPeerId = 'sara-android-${widget.sessionId}';
    final firstFrame = Completer<void>();
    _rtcRenderer.onFirstFrameRendered = () {
      if (!firstFrame.isCompleted) firstFrame.complete();
      if (mounted) setState(() => _rtcVideoReady = true);
    };

    final peer = MeteredPeer(MeteredPeerOptions(
      // The SDK calls this provider on first connect and on reconnect.
      // Each call obtains a fresh, session-scoped JWT from Sara's Worker.
      tokenProvider: () async {
        final credentials = await _request('metered_token');
        if (!SaraDesktopSessionScreen.acceptsMeteredTokenResponse(
          credentials,
          expectedChannel: channel,
          expectedPeerId: expectedAndroidPeerId,
        )) {
          throw StateError('Sara no devolvió un token Metered válido para esta sesión.');
        }
        return credentials['token'] as String;
      },
    ));
    _meteredPeer = peer;

    final expectedChromiumPeerId = 'sara-chromium-${widget.sessionId}';
    _meteredSubscriptions.add(peer.onPeerJoined.listen((remote) {
      // The channel is owner-scoped; still verify the server-signed peer
      // identity before rendering any remote media.
      if (remote.id != expectedChromiumPeerId ||
          remote.metadata?['app'] != 'sara-liveview' ||
          remote.metadata?['role'] != 'chromium' ||
          remote.metadata?['sessionId'] != widget.sessionId) {
        return;
      }
      _meteredSubscriptions.add(remote.onStreamAdded.listen((event) {
        if (event.metadata?['role'] != 'screen') return;
        final stream = event.stream;
        if (stream is! FlutterWebrtcMediaStream) return;
        // Re-bind on every stream-added event; Metered replaces stream
        // objects during reconnect while preserving the RemotePeer.
        unawaited(_bindMeteredStream(stream));
      }));
      _meteredSubscriptions.add(remote.onStreamRemoved.listen((_) {
        if (!mounted) return;
        _rtcRenderer.srcObject = null;
        setState(() {
          _rtcVideoReady = false;
          _meteredAudioTrackCount = 0;
          _meteredAudioEnabled = false;
          _audioMessage = 'La pista de audio Metered se desconectó.';
        });
      }));
      _meteredSubscriptions.add(remote.stateChanges.listen((change) {
        if (!mounted) return;
        final state = change.to.toString().split('.').last;
        if (state == 'reconnecting') {
          setState(() => _status = 'Chromium reconectando el video…');
        } else if (state == 'connected') {
          setState(() => _status = 'Chromium conectado · video en tiempo real');
        }
      }));
    }));
    _meteredSubscriptions.add(peer.onPeerLeft.listen((remote) {
      if (remote.id != expectedChromiumPeerId || !mounted) return;
      _rtcRenderer.srcObject = null;
      setState(() => _rtcVideoReady = false);
    }));
    _meteredSubscriptions.add(peer.stateChanges.listen((change) {
      if (!mounted) return;
      final state = change.to.toString().split('.').last;
      if (state == 'reconnecting') {
        setState(() => _status = 'Metered reconectando la transmisión…');
      } else if (state == 'joined') {
        setState(() => _status = 'Metered conectado · Live View en tiempo real');
      }
    }));
    _meteredSubscriptions.add(peer.onError.listen((error) {
      if (mounted) {
        setState(() => _error =
            'Metered Live View: ${error.toString().replaceFirst('Bad state: ', '')}');
      }
    }));

    // Listeners are attached before join so the browser peer already present
    // in the channel is received through the initial presence event.
    await peer.join(channel);
    if (peer.peerId != expectedAndroidPeerId) {
      throw StateError('Metered asignó una identidad Android inesperada.');
    }
    await firstFrame.future.timeout(const Duration(seconds: 18));
    if (mounted) {
      setState(() {
        _status = 'Live View conectado por Metered Realtime · video en tiempo real';
      });
    }
  }

  Future<void> _bindMeteredStream(FlutterWebrtcMediaStream stream) async {
    final nativeStream = stream.native;
    final audioTracks = nativeStream.getAudioTracks();
    for (final track in audioTracks) {
      track.enabled = true;
    }
    await _rtcRenderer.setSrcObject(stream: nativeStream);
    if (audioTracks.isNotEmpty) {
      await _rtcRenderer.setVolume(1.0);
    }
    if (!mounted) return;
    setState(() {
      _meteredAudioTrackCount = audioTracks.length;
      _meteredAudioEnabled = audioTracks.isNotEmpty;
      _audioMessage = audioTracks.isNotEmpty
          ? 'Audio recibido por Metered · ${audioTracks.length} pista(s).'
          : 'Metered conectó el video, pero no entregó una pista de audio.';
    });
  }

  Future<void> _stopMeteredStream() async {
    final subscriptions = List<StreamSubscription<dynamic>>.from(
      _meteredSubscriptions,
    );
    _meteredSubscriptions.clear();
    for (final subscription in subscriptions) {
      await subscription.cancel().catchError((Object _) {});
    }
    final peer = _meteredPeer;
    _meteredPeer = null;
    if (peer != null) {
      await peer.close().catchError((Object _) {});
    }
    if (_rtcRendererInitialized) _rtcRenderer.srcObject = null;
    _rtcVideoReady = false;
    _meteredAudioTrackCount = 0;
    _meteredAudioEnabled = false;
  }

  Future<void> _waitForIceGathering(RTCPeerConnection peer) async {
    if (await peer.getIceGatheringState() ==
        RTCIceGatheringState.RTCIceGatheringStateComplete) return;
    final done = Completer<void>();
    peer.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !done.isCompleted) done.complete();
    };
    await done.future.timeout(const Duration(seconds: 12), onTimeout: () {});
  }

  Future<void> _startWebRtcStream() async {
    final credentials = await _request('turn_credentials');
    final rawServers = credentials['iceServers'];
    if (rawServers is! List || rawServers.isEmpty) {
      throw StateError('Sara no devolvió servidores ICE válidos.');
    }
    final iceServers = rawServers.whereType<Map>()
        .map((server) => Map<String, dynamic>.from(server))
        .toList(growable: false);
    if (iceServers.isEmpty) throw StateError('La configuración ICE está vacía.');
    if (!_rtcRendererInitialized) {
      await _rtcRenderer.initialize();
      _rtcRendererInitialized = true;
    }
    final peer = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });
    _rtcPeerConnection = peer;
    final firstFrame = Completer<void>();
    _rtcRenderer.onFirstFrameRendered = () {
      if (!firstFrame.isCompleted) firstFrame.complete();
      if (mounted) setState(() => _rtcVideoReady = true);
    };
    peer.onTrack = (event) {
      if (event.track.kind == 'audio') {
        // WebRTC carries audio and video on the same Live View peer connection.
        event.track.enabled = true;
      } else if (event.track.kind == 'video' && event.streams.isNotEmpty) {
        _rtcRenderer.srcObject = event.streams.first;
      }
    };
    peer.onIceConnectionState = (state) {
      if (!mounted) return;
      if (state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
          state == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        setState(() => _status =
            'WebRTC perdió conexión. Se mantiene disponible MJPEG como respaldo.');
      }
    };
    await peer.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
    );
    await peer.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
    );
    final offer = await peer.createOffer({
      'offerToReceiveVideo': true,
      'offerToReceiveAudio': true,
    });
    await peer.setLocalDescription(offer);
    await _waitForIceGathering(peer);
    final local = await peer.getLocalDescription();
    if (local == null || local.sdp == null || local.sdp!.length < 100) {
      throw StateError('No se pudo generar la oferta SDP de WebRTC.');
    }
    final negotiated = await _request('webrtc_offer', extra: {
      'offer': {'type': 'offer', 'sdp': local.sdp},
    });
    final answer = negotiated['answer'];
    if (answer is! Map || answer['type'] != 'answer' || answer['sdp'] is! String) {
      throw StateError('Sara devolvió una respuesta SDP inválida.');
    }
    await peer.setRemoteDescription(
      RTCSessionDescription(answer['sdp'] as String, 'answer'),
    );
    await firstFrame.future.timeout(const Duration(seconds: 15));
    if (mounted) {
      setState(() {
        _status = 'Live View conectado por WebRTC · video en tiempo real';
      });
    }
  }

  Future<void> _stopWebRtc() async {
    await _stopMeteredStream();
    final peer = _rtcPeerConnection;
    _rtcPeerConnection = null;
    _rtcVideoReady = false;
    if (_rtcRendererInitialized) _rtcRenderer.srcObject = null;
    if (peer != null) {
      await peer.close().catchError((Object _) {});
      await peer.dispose().catchError((Object _) {});
    }
  }

  Future<void> _disposeWebRtc() async {
    await _stopWebRtc();
    if (_rtcRendererInitialized) {
      await _rtcRenderer.dispose();
      _rtcRendererInitialized = false;
    }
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
      if (widget.enableWebRtc) {
        try {
          await _startMeteredStream();
          return;
        } catch (meteredError) {
          // If Chromium joined but Android negotiation failed, release its
          // publisher before falling back to raw WebRTC or MJPEG.
          try {
            await _request('metered_stop');
          } catch (_) {}
          await _stopMeteredStream();
          if (mounted) {
            setState(() {
              _status = 'Metered no disponible; probando WebRTC/TURN directo.';
              _error = meteredError.toString().replaceFirst('Bad state: ', '');
            });
          }
        }
        try {
          await _startWebRtcStream();
          return;
        } catch (webrtcError) {
          await _stopWebRtc();
          if (mounted) {
            setState(() {
              _status = 'WebRTC no disponible; usando MJPEG de respaldo.';
              _error = webrtcError.toString().replaceFirst('Bad state: ', '');
            });
          }
        }
      } else if (mounted) {
        setState(() => _status = 'WebRTC desactivado en esta prueba; usando MJPEG.');
      }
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

  Future<void> _sendInput(Map<String, dynamic> input) {
    if (!_manualControl) return Future<void>.value();
    final result = _inputTail.then((_) => _dispatchInput(input));
    _inputTail = result.catchError((Object _) {});
    return result;
  }

  Future<void> _dispatchInput(Map<String, dynamic> input) async {
    if (!_manualControl) return;
    if (mounted) {
      setState(() {
        _error = null;
      });
    }
    try {
      await _request('manual_input', extra: {'input': input});
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
    }
  }

  Map<String, double> _remotePoint(Offset point, Size size) {
    final width = size.width <= 0 ? 1.0 : size.width;
    final height = size.height <= 0 ? 1.0 : size.height;
    return {
      'x': (point.dx / width * 1440).clamp(0.0, 1440.0),
      'y': (point.dy / height * 900).clamp(0.0, 900.0),
    };
  }

  List<Map<String, double>> _touchPoints(Size size) => _activeTouchPoints.values
      .map((point) => _remotePoint(point, size))
      .toList(growable: false);

  void _handleViewportPointerDown(PointerDownEvent event, Size size) {
    if (_resuming) return;
    if (event.kind == PointerDeviceKind.touch) {
      if (_activeTouchPoints.length >= 2) return;
      final wasEmpty = _activeTouchPoints.isEmpty;
      _activeTouchPoints[event.pointer] = event.localPosition;
      _touchInitialPoints[event.pointer] = event.localPosition;
      _touchLastPoints[event.pointer] = event.localPosition;
      if (wasEmpty) {
        _singleTouchMoved = false;
        _suppressTapAfterMulti = false;
        _longPressPointer = event.pointer;
        _longPressDragActive = false;
        _longPressTimer?.cancel();
        _longPressTimer = Timer(const Duration(milliseconds: 500), () {
          _longPressTimer = null;
          if (!mounted || !_manualControl || _multiTouchActive ||
              !_activeTouchPoints.containsKey(event.pointer)) return;
          final origin = _touchInitialPoints[event.pointer];
          if (origin == null) return;
          _longPressDragActive = true;
          _singleTouchMoved = true;
          unawaited(_sendInput({
            'type': 'mouse_down',
            ..._remotePoint(origin, size),
            'button': 'left',
          }));
        });
        return;
      }
      _longPressTimer?.cancel();
      _longPressTimer = null;
      if (_longPressDragActive && _longPressPointer != null) {
        final dragPoint = _activeTouchPoints[_longPressPointer!];
        if (dragPoint != null) {
          unawaited(_sendInput({
            'type': 'mouse_up',
            ..._remotePoint(dragPoint, size),
            'button': 'left',
          }));
        }
      }
      _longPressDragActive = false;
      _longPressPointer = null;
      _multiTouchActive = true;
      _suppressTapAfterMulti = true;
      _touchMoveTimer?.cancel();
      _pendingWheelDeltaY = 0;
      unawaited(_sendInput({
        'type': 'touch_start',
        'points': _touchPoints(size),
      }));
      return;
    }
    _activeMousePointers.add(event.pointer);
    unawaited(_sendInput({
      'type': 'mouse_down',
      ..._remotePoint(event.localPosition, size),
      'button': 'left',
    }));
  }

  void _handleViewportPointerMove(PointerMoveEvent event, Size size) {
    if (_resuming) return;
    if (_activeTouchPoints.containsKey(event.pointer)) {
      final previous = _touchLastPoints[event.pointer] ?? event.localPosition;
      _activeTouchPoints[event.pointer] = event.localPosition;
      _touchLastPoints[event.pointer] = event.localPosition;
      if (_longPressDragActive && _longPressPointer == event.pointer) {
        unawaited(_sendInput({
          'type': 'mouse_move',
          ..._remotePoint(event.localPosition, size),
        }));
      } else if (_multiTouchActive) {
        _touchMoveTimer ??= Timer(const Duration(milliseconds: 120), () {
          _touchMoveTimer = null;
          if (_activeTouchPoints.isNotEmpty && mounted && _manualControl) {
            unawaited(_sendInput({
              'type': 'touch_move',
              'points': _touchPoints(size),
            }));
          }
        });
      } else {
        final initial = _touchInitialPoints[event.pointer] ?? event.localPosition;
        if ((event.localPosition - initial).distance > 8) {
          _singleTouchMoved = true;
          _pendingWheelDeltaY += previous.dy - event.localPosition.dy;
          _touchMoveTimer ??= Timer(const Duration(milliseconds: 120), () {
            _flushTouchScroll();
          });
        }
      }
    } else if (_activeMousePointers.contains(event.pointer)) {
      unawaited(_sendInput({
        'type': 'mouse_move',
        ..._remotePoint(event.localPosition, size),
      }));
    }
  }

  void _flushTouchScroll() {
    _touchMoveTimer?.cancel();
    _touchMoveTimer = null;
    final deltaY = (_pendingWheelDeltaY * 4).clamp(-2000.0, 2000.0);
    _pendingWheelDeltaY = 0;
    if (deltaY != 0 && mounted && _manualControl) {
      unawaited(_sendInput({
        'type': 'wheel',
        'deltaX': 0,
        'deltaY': deltaY,
      }));
    }
  }

  void _handleViewportPointerEnd(PointerEvent event, Size size) {
    if (_activeTouchPoints.containsKey(event.pointer)) {
      _touchMoveTimer?.cancel();
      if (_longPressDragActive && _longPressPointer == event.pointer) {
        _longPressTimer?.cancel();
        _longPressTimer = null;
        unawaited(_sendInput({
          'type': 'mouse_up',
          ..._remotePoint(event.localPosition, size),
          'button': 'left',
        }));
        _activeTouchPoints.remove(event.pointer);
        _touchInitialPoints.remove(event.pointer);
        _touchLastPoints.remove(event.pointer);
        _longPressDragActive = false;
        _longPressPointer = null;
        _singleTouchMoved = false;
        _suppressTapAfterMulti = false;
      } else if (_multiTouchActive) {
        if (_touchMoveTimer != null && _activeTouchPoints.isNotEmpty) {
          unawaited(_sendInput({
            'type': 'touch_move',
            'points': _touchPoints(size),
          }));
        }
        _activeTouchPoints.remove(event.pointer);
        _touchInitialPoints.remove(event.pointer);
        _touchLastPoints.remove(event.pointer);
        final remainingPoints = _touchPoints(size);
        _multiTouchActive = false;
        unawaited(_sendInput({'type': 'touch_end', 'points': <Object>[]}).then((_) {
          if (remainingPoints.isNotEmpty && mounted && _manualControl) {
            return _sendInput({
              'type': 'touch_start',
              'points': remainingPoints,
            });
          }
        }));
        if (_activeTouchPoints.isNotEmpty) {
          final remainingId = _activeTouchPoints.keys.first;
          _touchInitialPoints[remainingId] = _activeTouchPoints[remainingId]!;
          _touchLastPoints[remainingId] = _activeTouchPoints[remainingId]!;
        } else {
          _suppressTapAfterMulti = false;
        }
      } else {
        _longPressTimer?.cancel();
        _longPressTimer = null;
        _longPressPointer = null;
        _flushTouchScroll();
        final point = event.localPosition;
        final shouldClick = !_singleTouchMoved && !_suppressTapAfterMulti;
        _activeTouchPoints.remove(event.pointer);
        _touchInitialPoints.remove(event.pointer);
        _touchLastPoints.remove(event.pointer);
        if (shouldClick && mounted && _manualControl) {
          unawaited(_sendInput({
            'type': 'mouse',
            ..._remotePoint(point, size),
            'button': 'left',
          }));
        }
        if (_activeTouchPoints.isEmpty) {
          _singleTouchMoved = false;
          _suppressTapAfterMulti = false;
        }
      }
    } else if (_activeMousePointers.remove(event.pointer)) {
      unawaited(_sendInput({
        'type': 'mouse_up',
        ..._remotePoint(event.localPosition, size),
        'button': 'left',
      }));
    }
  }

  // ignore: experimental_member_use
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
    if (_meteredAudioTrackCount > 0) {
      setState(() {
        _audioBusy = true;
        _audioMessage = null;
      });
      try {
        final enable = !_meteredAudioEnabled;
        if (enable) {
          await Helper.setSpeakerphoneOnButPreferBluetooth();
        } else {
          await Helper.setSpeakerphoneOn(false);
        }
        await _rtcRenderer.setVolume(enable ? 1.0 : 0.0);
        var message = enable
            ? 'Salida activada: altavoz con Bluetooth preferido.'
            : 'Audio Metered silenciado.';
        if (enable) {
          try {
            final diagnostic = await _request('metered_status');
            message += ' PCM: ${diagnostic['audio_frames_captured'] ?? '?'} muestras; '
                '${diagnostic['audio_frames_non_silent'] ?? '?'} no silenciosas; '
                '${diagnostic['audio_frames_sent'] ?? '?'} enviadas; '
                'RMS ${diagnostic['audio_rms'] ?? '?'}.';
          } catch (_) {
            message += ' Diagnóstico de origen aún no disponible.';
          }
        }
        if (mounted) {
          setState(() {
            _meteredAudioEnabled = enable;
            _audioMessage = message;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() => _audioMessage = 'No se pudo cambiar el volumen de Metered.');
        }
      } finally {
        if (mounted) setState(() => _audioBusy = false);
      }
      return;
    }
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
    _meteredAudioEnabled = false;
    _meteredAudioTrackCount = 0;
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
      _status = 'Comprobando que ya no haya credenciales ni verificaciones…';
    });
    try {
      _touchMoveTimer?.cancel();
      if (_activeTouchPoints.isNotEmpty) {
        _activeTouchPoints.clear();
        _touchInitialPoints.clear();
        _touchLastPoints.clear();
        _multiTouchActive = false;
        await _sendInput({'type': 'touch_end', 'points': <Object>[]});
      }
      await _inputTail;
      // Release the authenticated backend lock first. If the Worker or remote
      // Chromium cannot confirm the handoff, keep Live View running so the user
      // can retry instead of leaving a human-owned session with a dead screen.
      final resumed = await _request('manual_resume');
      if (resumed['state'] != 'ai' || resumed['same_session'] != true) {
        throw StateError('Sara no confirmó el control AI en la misma sesión.');
      }
      // The remote publisher is stopped by manual_resume. Clean up Android's
      // local peer only after the backend confirms the same browser is unlocked.
      await _stopLiveAudio().catchError((Object _) {});
      await _stopWebRtc().catchError((Object _) {});
      _audioMessage = null;
      _refreshTimer?.cancel();
      await _streamSubscription?.cancel().catchError((Object _) {});
      _streamSubscription = null;
      _streamBuffer.clear();
      if (!mounted) return;
      setState(() {
        _manualControl = false;
        _screenshot = null;
        _status = 'Sara recuperó el control de Chromium en la misma sesión.';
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
    return Scaffold(
      appBar: AppBar(title: const Text('Sara · Live View')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          children: [
            Text(
              'Sitio solicitado: ${Uri.tryParse(widget.targetUrl)?.host ?? 'Navegador remoto'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 10),
            if (_status != null)
              Text(_status!, key: const ValueKey('sara-desktop-status')),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!.contains('rate_limit_exceeded')
                    ? 'Se alcanzó temporalmente el límite de solicitudes. Espera un momento antes de volver a intentar.'
                    : _error!,
                key: const ValueKey('sara-desktop-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if ((_screenshot != null || _rtcVideoReady) && _manualControl)
              LayoutBuilder(
                builder: (context, constraints) {
                  final viewportSize = Size(
                    constraints.maxWidth,
                    constraints.maxWidth * 900 / 1440,
                  );
                  return GestureDetector(
                    key: const ValueKey('sara-playwright-live-view'),
                    behavior: HitTestBehavior.opaque,
                    // Claim drags/pinches so the surrounding page does not
                    // scroll while the user is operating the remote browser.
                    onScaleStart: (_) {},
                    onScaleUpdate: (_) {},
                    onScaleEnd: (_) {},
                    child: Listener(
                      onPointerDown: (event) =>
                          _handleViewportPointerDown(event, viewportSize),
                      onPointerMove: (event) =>
                          _handleViewportPointerMove(event, viewportSize),
                      onPointerUp: (event) =>
                          _handleViewportPointerEnd(event, viewportSize),
                      onPointerCancel: (event) =>
                          _handleViewportPointerEnd(event, viewportSize),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 1440 / 900,
                          child: _rtcVideoReady
                              ? RTCVideoView(_rtcRenderer)
                              : Image.memory(
                                  _screenshot!,
                                  key: const ValueKey('sara-playwright-live-screenshot'),
                                  fit: BoxFit.contain,
                                  gaplessPlayback: true,
                                ),
                        ),
                      ),
                    ),
                  );
                },
              )
            else if (_manualControl)
              const AspectRatio(
                aspectRatio: 1440 / 900,
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_manualControl && defaultTargetPlatform == TargetPlatform.android) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('sara-playwright-live-audio'),
                  onPressed: _audioBusy ? null : _toggleLiveAudio,
                  icon: _audioBusy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                      (_meteredAudioTrackCount > 0
                              ? _meteredAudioEnabled
                              : _audioEnabled)
                          ? Icons.volume_off
                          : Icons.volume_up,
                    ),
                  label: Text(_audioBusy
                      ? 'Conectando audio…'
                      : _meteredAudioTrackCount > 0
                          ? _meteredAudioEnabled
                              ? 'Silenciar audio Metered'
                              : 'Activar audio Metered'
                          : _audioEnabled
                              ? 'Silenciar audio de respaldo'
                              : 'Activar audio de respaldo'),
                ),
              ),
              if (_audioMessage != null)
                Text(_audioMessage!, key: const ValueKey('sara-playwright-audio-status')),
            ],
            if (_manualControl) ...[
              const SizedBox(height: 10),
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
                        labelText: 'Teclado remoto · toca la página y escribe',
                        helperText: 'Escribe y toca enviar para escribir en la página',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _sendKeyboardText(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    key: const ValueKey('sara-playwright-open-keyboard'),
                    onPressed: _resuming ? null : () => _keyboardFocusNode.requestFocus(),
                    icon: const Icon(Icons.keyboard),
                    tooltip: 'Abrir teclado Android para escribir en la página',
                  ),
                  IconButton.filled(
                    key: const ValueKey('sara-playwright-send-text'),
                    onPressed: _resuming ? null : _sendKeyboardText,
                    icon: const Icon(Icons.send),
                    tooltip: 'Enviar texto al navegador',
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  _remoteKeyButton('⌫', 'Backspace', key: 'sara-key-backspace'),
                  _remoteKeyButton('Tab', 'Tab', key: 'sara-key-tab'),
                  OutlinedButton(
                    key: const ValueKey('sara-key-shift'),
                    onPressed: _toggleRemoteShift,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _remoteShift
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                    ),
                    child: const Text('Shift'),
                  ),
                  _remoteKeyButton('Enter', 'Enter', key: 'sara-key-enter'),
                  _remoteKeyButton('Esc', 'Escape', key: 'sara-key-escape'),
                  _remoteKeyButton('←', 'ArrowLeft', key: 'sara-key-left'),
                  _remoteKeyButton('↑', 'ArrowUp', key: 'sara-key-up'),
                  _remoteKeyButton('↓', 'ArrowDown', key: 'sara-key-down'),
                  _remoteKeyButton('→', 'ArrowRight', key: 'sara-key-right'),
                  _remoteKeyButton('Del', 'Delete', key: 'sara-key-delete'),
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
                    : 'Continuar con Sara'),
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
            const ExpansionTile(
              title: Text('Detalles de la conexión'),
              children: [ListTile(title: Text('Freestyle · Chromium · Playwright'))],
            ),
            const Text(
              'Introduce credenciales y códigos solo aquí, directamente en el navegador. No los escribas en el chat. Sara no puede operar mientras el control manual está activo. Si hay CAPTCHA o una verificación pendiente, la reanudación será rechazada.',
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


