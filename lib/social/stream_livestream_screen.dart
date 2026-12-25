import 'package:flutter/material.dart';
import 'package:stream_video_flutter/stream_video_flutter.dart';

import '../chat/stream_chat_session.dart';

String newStreamLivestreamCallId(DateTime time, int seed) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  var value = seed & 0x7fffffff;
  final suffix = List.generate(6, (_) {
    value = (value * 1103515245 + 12345) & 0x7fffffff;
    return chars[value % chars.length];
  }).join();
  return 'live-${time.millisecondsSinceEpoch}-$suffix';
}

class StreamLivestreamScreen extends StatefulWidget {
  const StreamLivestreamScreen({
    super.key,
    required this.uid,
    required this.displayName,
  });

  final String uid;
  final String displayName;

  @override
  State<StreamLivestreamScreen> createState() => _StreamLivestreamScreenState();
}

class _StreamLivestreamScreenState extends State<StreamLivestreamScreen> {
  late final StreamChatSessionService _sessions;
  Future<void>? _initializeFuture;
  Call? _call;
  String? _callId;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sessions = StreamChatSessionService();
    _initializeFuture = _initialize();
  }

  Future<void> _initialize() async {
    final session = await _sessions.createSession(expectedUserId: widget.uid);
    if (!StreamVideo.isInitialized()) {
      final client = StreamVideo(
        session.apiKey,
        user: User.regular(
          userId: widget.uid,
          name: widget.displayName.trim().isEmpty ? widget.uid : widget.displayName.trim(),
        ),
        userToken: session.token,
        tokenLoader: (requestedUserId) async {
          if (requestedUserId != widget.uid) {
            throw StateError('Stream solicitó una sesión para otro usuario.');
          }
          final refreshed = await _sessions.createSession(expectedUserId: widget.uid);
          if (refreshed.apiKey != session.apiKey || refreshed.userId != widget.uid) {
            throw const FormatException('La renovación de Stream no coincide con el usuario actual.');
          }
          return refreshed.token;
        },
      );
      final connected = await client.connect(registerPushDevice: false);
      if (connected.isFailure) {
        await client.disconnect();
        await StreamVideo.reset();
        throw StateError('No se pudo conectar Stream Video: ${connected.when(failure: (error) => error, success: (_) => 'desconocido')}');
      }
    } else {
      final video = StreamVideo.instance;
      if (video.currentUser.id != widget.uid || video.apiKey != session.apiKey) {
        throw StateError('Stream Video ya está conectado con otra cuenta; cierra la sesión y vuelve a entrar.');
      }
    }
  }

  String _newCallId() {
    final secureSeed = DateTime.now().microsecondsSinceEpoch ^ widget.uid.hashCode;
    return newStreamLivestreamCallId(DateTime.now().toUtc(), secureSeed);
  }

  Future<void> _startLivestream() async {
    if (_busy || _call != null) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _initializeFuture;
      final id = _newCallId();
      final call = StreamVideo.instance.makeCall(
        callType: StreamCallType.liveStream(),
        id: id,
        preferences: DefaultCallPreferences(
          audioConfigurationPolicy: const AudioConfigurationPolicy.broadcaster(),
        ),
      );
      final created = await call.getOrCreate(
        members: [MemberRequest(userId: widget.uid, role: 'host')],
      );
      if (created.isFailure) {
        throw StateError('Stream no permitió crear el livestream. Revisa el rol host y CreateCall en el dashboard de Video.');
      }
      final joined = await call.join(
        connectOptions: CallConnectOptions(
          camera: TrackOption.enabled(),
          microphone: TrackOption.enabled(),
        ),
      );
      if (joined.isFailure) {
        await call.leave();
        throw StateError('No se pudo preparar cámara y micrófono en Stream.');
      }
      if (!mounted) {
        await call.leave();
        return;
      }
      setState(() { _call = call; _callId = id; });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _goLive() async {
    final call = _call;
    if (call == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await call.goLive(startHls: true);
      if (result.isFailure) {
        throw StateError('No se pudo iniciar la transmisión HLS. Revisa que HLS esté habilitado y el host tenga start-broadcast-call en Stream Video.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopLive() async {
    final call = _call;
    if (call == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await call.end();
      if (result.isFailure) throw StateError('Stream no pudo finalizar el directo.');
      await call.leave();
      if (mounted) setState(() { _call = null; _callId = null; });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _sessions.close();
    final activeCall = _call;
    if (activeCall != null) {
      activeCall.leave();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Transmitir en vivo · Stream')),
        body: FutureBuilder<void>(
          future: _initializeFuture,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _message('Stream Video no disponible: ${snapshot.error}');
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final call = _call;
            if (call == null) {
              return Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.live_tv_outlined, size: 52),
                  const SizedBox(height: 16),
                  const Text('Crea un directo con la cámara de este dispositivo. Stream iniciará HLS para los espectadores.'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy ? null : _startLivestream,
                    icon: const Icon(Icons.videocam_outlined),
                    label: Text(_busy ? 'Preparando…' : 'Preparar directo'),
                  ),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, textAlign: TextAlign.center)),
                ]),
              ));
            }
            return Column(children: [
              Expanded(child: StreamCallContainer(
                call: call,
                callContentWidgetBuilder: (context, call) => StreamCallContent(call: call),
              )),
              Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                PartialCallStateBuilder(
                  call: call,
                  selector: (state) => (isBackstage: state.isBackstage, isBroadcasting: state.isBroadcasting, hlsUrl: state.egress.hlsPlaylistUrl, rtmp: state.rtmpIngress),
                  builder: (context, state) => Column(children: [
                    Text(state.isBroadcasting ? 'En vivo · HLS activo' : 'Sala preparada${state.isBackstage ? ' · backstage' : ''}'),
                    if (state.isBroadcasting && (state.hlsUrl?.isNotEmpty ?? false)) ...[
                      SelectableText('HLS: ${state.hlsUrl}'),
                      OutlinedButton.icon(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (context) => Dialog.fullscreen(
                            child: Stack(children: [
                              LivestreamPlayer(call: call),
                              Positioned(
                                right: 12,
                                top: 12,
                                child: IconButton.filledTonal(
                                  onPressed: () => Navigator.of(context).pop(),
                                  icon: const Icon(Icons.close),
                                ),
                              ),
                            ]),
                          ),
                        ),
                        icon: const Icon(Icons.visibility_outlined),
                        label: const Text('Vista previa'),
                      ),
                    ],
                    if (state.rtmp.isNotEmpty) ...[
                      SelectableText('Servidor RTMP para OBS: ${state.rtmp}'),
                      const Text(
                        'Clave de emisión: API_KEY/USER_TOKEN. Usa una cuenta técnica dedicada para OBS y genera su token en el backend; no compartas el token personal de tu sesión.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                    if (state.isBackstage)
                      FilledButton.icon(onPressed: _busy ? null : _goLive, icon: const Icon(Icons.play_arrow), label: Text(_busy ? 'Iniciando…' : 'Salir en vivo · HLS'))
                    else
                      OutlinedButton.icon(onPressed: _busy ? null : _stopLive, icon: const Icon(Icons.stop), label: Text(_busy ? 'Deteniendo…' : 'Terminar directo')),
                  ]),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                if (_callId != null) SelectableText('ID del directo: $_callId'),
              ])),
            ]);
          },
        ),
      );

  Widget _message(String value) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(value, textAlign: TextAlign.center)));
}
