import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:stream_video_flutter/stream_video_flutter.dart';

import '../chat/stream_chat_session.dart';
import 'stream_livestream_chat.dart';

CallParticipantState? _selectLocalParticipant(CallState state) =>
    state.localParticipant;

/// Native camera/microphone livestream host using Stream Video WebRTC.
/// The same call can start HLS for viewers after the host goes live.
class StreamCameraLivestreamScreen extends StatefulWidget {
  const StreamCameraLivestreamScreen({
    super.key,
    required this.uid,
    required this.displayName,
  });

  final String uid;
  final String displayName;

  @override
  State<StreamCameraLivestreamScreen> createState() =>
      _StreamCameraLivestreamScreenState();
}

class _StreamCameraLivestreamScreenState
    extends State<StreamCameraLivestreamScreen> {
  final StreamChatSessionService _sessions = StreamChatSessionService();
  StreamVideo? _client;
  Call? _call;
  bool _busy = false;
  bool _isLive = false;
  bool _cameraEnabled = true;
  bool _microphoneEnabled = true;
  String? _error;
  String? _hlsUrl;

  Future<void> _prepareAndJoin() async {
    if (_busy || _call != null) return;
    StreamVideo? pendingClient;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final permissions = await [
        Permission.camera,
        Permission.microphone,
      ].request();
      if (permissions.values.any((status) => !status.isGranted)) {
        throw StateError(
          'OmniStudio necesita permiso de cámara y micrófono para transmitir.',
        );
      }

      final session = await _sessions.createSession(
        expectedUserId: widget.uid,
      );

      final client = StreamVideo(
        session.apiKey,
        user: User.regular(
          userId: widget.uid,
          name: widget.displayName,
        ),
        userToken: session.token,
        options: StreamVideoOptions(autoConnect: false),
        failIfSingletonExists: false,
      );
      pendingClient = client;

      final connection = await client.connect();
      if (connection.isFailure) {
        throw StateError(
          connection.getErrorOrNull()?.message ??
              'No se pudo conectar con Stream Video.',
        );
      }

      final randomSuffix = Random.secure().nextInt(0x7fffffff).toRadixString(36);
      final callId =
          'live-${DateTime.now().toUtc().millisecondsSinceEpoch}-$randomSuffix';
      final call = client.makeCall(
        callType: StreamCallType.liveStream(),
        id: callId,
      );

      final created = await call.getOrCreate(
        members: [
          MemberRequest(userId: widget.uid, role: 'host'),
        ],
      );
      if (created.isFailure) {
        throw StateError(
          created.getErrorOrNull()?.message ??
              'Stream no pudo crear el directo.',
        );
      }

      final joined = await call.join(
        hintHighScaleLivestreamPublisher: true,
        connectOptions: CallConnectOptions(
          camera: TrackOption.fromSetting(enabled: true),
          microphone: TrackOption.fromSetting(enabled: true),
        ),
      );
      if (joined.isFailure) {
        await call.leave();
        throw StateError(
          joined.getErrorOrNull()?.message ??
              'No se pudo activar la cámara y el micrófono.',
        );
      }

      call.callEvents.on<StreamCallBroadcastingStartedEvent>((event) {
        final playlist = resolveLivestreamHlsUrl(
          eventUrl: event.hlsPlaylistUrl,
          stateUrl: call.state.value.egress.hlsPlaylistUrl,
        );
        if (playlist != null && mounted) {
          setState(() => _hlsUrl = playlist);
        }
      });
      call.callEvents.on<StreamCallBroadcastingFailedEvent>((event) {
        if (mounted) {
          setState(() => _error = 'Stream no pudo iniciar la señal HLS.');
        }
      });

      if (!mounted) {
        await call.end();
        await call.leave();
        await client.disconnect();
        await client.dispose();
        pendingClient = null;
        return;
      }
      setState(() {
        _client = client;
        pendingClient = null;
        _call = call;
        _cameraEnabled = true;
        _microphoneEnabled = true;
      });
    } catch (error) {
      final client = pendingClient;
      if (client != null) {
        await client.disconnect();
        await client.dispose();
      }
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _goLive() async {
    final call = _call;
    if (_busy || call == null || _isLive) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await call.goLive(startHls: true);
      if (result.isFailure) {
        throw StateError(
          result.getErrorOrNull()?.message ??
              'Stream no pudo iniciar la transmisión HLS.',
        );
      }
      if (mounted) {
        setState(() {
          _isLive = true;
          _hlsUrl = resolveLivestreamHlsUrl(
            stateUrl: call.state.value.egress.hlsPlaylistUrl,
          );
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleCamera() async {
    final call = _call;
    if (call == null || _busy) return;
    final enabled = !_cameraEnabled;
    try {
      await call.setCameraEnabled(enabled: enabled);
      if (mounted) setState(() => _cameraEnabled = enabled);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _toggleMicrophone() async {
    final call = _call;
    if (call == null || _busy) return;
    final enabled = !_microphoneEnabled;
    try {
      await call.setMicrophoneEnabled(enabled: enabled);
      if (mounted) setState(() => _microphoneEnabled = enabled);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _endLivestream() async {
    final call = _call;
    if (_busy || call == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await call.end();
      if (result.isFailure) {
        throw StateError(
          result.getErrorOrNull()?.message ??
              'Stream no pudo finalizar el directo.',
        );
      }
      await call.leave();
      final client = _client;
      if (client != null) {
        await client.disconnect();
        await client.dispose();
      }
      if (mounted) {
        setState(() {
          _client = null;
          _call = null;
          _isLive = false;
          _hlsUrl = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cleanupClient() async {
    final call = _call;
    if (call != null) {
      await call.end();
      await call.leave();
    }
    final client = _client;
    if (client != null) {
      await client.disconnect();
      await client.dispose();
    }
    _sessions.close();
  }

  @override
  void dispose() {
    unawaited(_cleanupClient());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final call = _call;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Transmitir desde el teléfono'),
        actions: [
          if (_isLive)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Chip(
                  avatar: Icon(Icons.circle, color: Colors.red, size: 10),
                  label: Text('EN VIVO'),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: call == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.videocam, size: 64),
                          const SizedBox(height: 16),
                          const Text(
                            'Transmite directamente con la cámara y el micrófono del teléfono. Stream envía el video por WebRTC y puede generar HLS para los espectadores.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed:
                                _busy ? null : _prepareAndJoin,
                            icon: const Icon(Icons.camera_alt),
                            label: Text(
                              _busy
                                  ? 'Preparando cámara…'
                                  : 'Preparar cámara',
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : Stack(
                    children: [
                      Positioned.fill(
                        child: PartialCallStateBuilder(
                          call: call,
                          selector: _selectLocalParticipant,
                          builder: (context, participant) {
                            if (participant == null) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }
                            return StreamCallParticipant(
                              call: call,
                              participant: participant,
                              showConnectionQualityIndicator: false,
                              showParticipantLabel: false,
                              showSpeakerBorder: false,
                            );
                          },
                        ),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 20,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton.filledTonal(
                              tooltip: _cameraEnabled
                                  ? 'Apagar cámara'
                                  : 'Encender cámara',
                              onPressed: _toggleCamera,
                              icon: Icon(
                                _cameraEnabled
                                    ? Icons.videocam
                                    : Icons.videocam_off,
                              ),
                            ),
                            const SizedBox(width: 16),
                            IconButton.filledTonal(
                              tooltip: _microphoneEnabled
                                  ? 'Silenciar micrófono'
                                  : 'Activar micrófono',
                              onPressed: _toggleMicrophone,
                              icon: Icon(
                                _microphoneEnabled
                                    ? Icons.mic
                                    : Icons.mic_off,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          if (call != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_hlsUrl != null)
                    SelectableText(
                      'HLS para espectadores: $_hlsUrl',
                      textAlign: TextAlign.center,
                    ),
                  if (_isLive)
                    StreamLivestreamChatPanel(
                      uid: widget.uid,
                      displayName: widget.displayName,
                      callId: call.id,
                      isHost: true,
                      hlsUrl: _hlsUrl,
                    ),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : _isLive
                            ? _endLivestream
                            : _goLive,
                    icon: Icon(
                      _isLive ? Icons.stop_circle : Icons.play_circle,
                    ),
                    label: Text(
                      _busy
                          ? 'Procesando…'
                          : _isLive
                              ? 'Finalizar transmisión'
                              : 'Salir en vivo + HLS',
                    ),
                  ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
