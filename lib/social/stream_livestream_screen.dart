import 'package:flutter/material.dart';

import 'stream_video_call_service.dart';
import '../chat/chat_video_player.dart';

bool isValidStreamLivestreamCallId(String value) =>
    RegExp(r'^live-\d+-[a-z0-9]{6}$').hasMatch(value);

String newStreamLivestreamCallId(DateTime time, int seed) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  var value = seed & 0x7fffffff;
  final suffix = List.generate(6, (_) {
    value = (value * 1103515245 + 12345) & 0x7fffffff;
    return chars[value % chars.length];
  }).join();
  return 'live-\${time.millisecondsSinceEpoch}-\${suffix}';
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
  late final StreamVideoCallService _service;
  StreamLivestreamSession? _session;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = StreamVideoCallService(userId: widget.uid);
  }

  Future<void> _run(Future<StreamLivestreamSession> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final session = await action();
      if (mounted) setState(() => _session = session);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _service.stop();
      if (mounted) setState(() => _session = null);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(title: const Text('Directo de Stream · Staging')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Icon(Icons.live_tv_outlined, size: 52),
        const SizedBox(height: 16),
        const Text(
          'La cámara sale por OBS mediante RTMP. Stream entrega HLS para espectadores. No se usa WebRTC desde el teléfono, así se conservan las llamadas existentes.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        if (session == null)
          FilledButton.icon(
            onPressed: _busy ? null : () => _run(_service.create),
            icon: const Icon(Icons.settings_input_antenna),
            label: Text(_busy ? 'Preparando…' : 'Crear sala en Stream'),
          ),
        if (session != null) ...[
          SelectableText('ID de Stream: ${session.callId}'),
          const SizedBox(height: 10),
          if (session.isLive) ...[
            const Text('HLS está en vivo.'),
            if (session.hlsPlaylistUrl case final url?) ...[
              SelectableText('HLS: $url'),
              OutlinedButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => Dialog(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: ChatVideoPlayer(
                        source: Uri.parse(url),
                        thumbnailUrl: null,
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('Previsualizar HLS'),
              ),
            ],
            OutlinedButton.icon(
              onPressed: _busy ? null : _stop,
              icon: const Icon(Icons.stop),
              label: Text(_busy ? 'Terminando…' : 'Terminar HLS'),
            ),
          ] else ...[
            const Text('Sala creada. Configura OBS con la dirección y clave de Stream, inicia la entrada RTMP y luego comienza HLS.'),
            const SizedBox(height: 12),
            SelectableText('Servidor RTMP: ${session.rtmpAddress}'),
            SelectableText('Clave RTMP: ${session.apiKey}/${session.token}'),
            const Text(
              'La clave incluye un token temporal de Stream. No la publiques ni la compartas; úsala solo en tu OBS de confianza.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : () => _run(_service.goLive),
              icon: const Icon(Icons.play_arrow),
              label: Text(_busy ? 'Iniciando…' : 'Iniciar HLS'),
            ),
          ],
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ]),
    );
  }
}
).hasMatch(value);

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
  late final StreamVideoCallService _service;
  StreamLivestreamSession? _session;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = StreamVideoCallService(userId: widget.uid);
  }

  Future<void> _run(Future<StreamLivestreamSession> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final session = await action();
      if (mounted) setState(() => _session = session);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _service.stop();
      if (mounted) setState(() => _session = null);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(title: const Text('Directo de Stream · Staging')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Icon(Icons.live_tv_outlined, size: 52),
        const SizedBox(height: 16),
        const Text(
          'La cámara sale por OBS mediante RTMP. Stream entrega HLS para espectadores. No se usa WebRTC desde el teléfono, así se conservan las llamadas existentes.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        if (session == null)
          FilledButton.icon(
            onPressed: _busy ? null : () => _run(_service.create),
            icon: const Icon(Icons.settings_input_antenna),
            label: Text(_busy ? 'Preparando…' : 'Crear sala en Stream'),
          ),
        if (session != null) ...[
          SelectableText('ID de Stream: ${session.callId}'),
          const SizedBox(height: 10),
          if (session.isLive) ...[
            const Text('HLS está en vivo.'),
            if (session.hlsPlaylistUrl case final url?)
              SelectableText('HLS: $url'),
            OutlinedButton.icon(
              onPressed: _busy ? null : _stop,
              icon: const Icon(Icons.stop),
              label: Text(_busy ? 'Terminando…' : 'Terminar HLS'),
            ),
          ] else ...[
            const Text('Sala creada. Configura OBS con la dirección y clave de Stream, inicia la entrada RTMP y luego comienza HLS.'),
            const SizedBox(height: 12),
            SelectableText('Servidor RTMP: ${session.rtmpAddress}'),
            SelectableText('Clave RTMP: ${session.apiKey}/${session.token}'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : () => _run(_service.goLive),
              icon: const Icon(Icons.play_arrow),
              label: Text(_busy ? 'Iniciando…' : 'Iniciar HLS'),
            ),
          ],
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ]),
    );
  }
}
