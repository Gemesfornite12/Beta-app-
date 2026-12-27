import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'stream_camera_livestream_screen.dart';
import 'stream_video_call_service.dart';
import '../chat/chat_video_player.dart';
import 'stream_livestream_chat.dart';
import 'onvo_host_contact_screen.dart';

bool isValidStreamLivestreamCallId(String value) =>
    RegExp(r'^live-\d+-[a-z0-9]{6}$').hasMatch(value);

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
    setState(() {
      _busy = true;
      _error = null;
    });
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
    setState(() {
      _busy = true;
      _error = null;
    });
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
      appBar: AppBar(title: const Text('Transmisiones en vivo · Stream')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          StreamLiveDirectory(uid: widget.uid, displayName: widget.displayName),
          Card(
            child: ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: const Text('Datos del anfitrión para donaciones'),
              subtitle: const Text('Configura tu correo de contacto para el futuro onboarding de ONVO.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OnvoHostContactScreen(
                    uid: widget.uid,
                    initialEmail: FirebaseAuth.instance.currentUser?.email,
                  ),
                ),
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Icon(Icons.phone_iphone, size: 44),
                  const SizedBox(height: 12),
                  const Text(
                    'Transmitir desde este teléfono',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Usa la cámara y el micrófono del dispositivo. Stream envía el directo por WebRTC y puede generar HLS para los espectadores.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => StreamCameraLivestreamScreen(
                                  uid: widget.uid,
                                  displayName: widget.displayName,
                                ),
                              ),
                            ),
                    icon: const Icon(Icons.videocam),
                    label: const Text('Iniciar con la cámara'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Icon(Icons.settings_input_antenna, size: 40),
                  const SizedBox(height: 8),
                  const Text(
                    'Transmitir desde OBS (RTMP)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Crea una entrada RTMP para OBS u otro codificador externo y distribuye el directo mediante HLS.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  if (session == null)
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _run(_service.create),
                      icon: const Icon(Icons.add_link),
                      label: Text(
                        _busy ? 'Preparando…' : 'Crear entrada RTMP',
                      ),
                    ),
                  if (session != null) ...[
                    SelectableText('ID de Stream: ${session.callId}'),
                    const SizedBox(height: 8),
                    SelectableText('Servidor RTMP: ${session.rtmpAddress}'),
                    SelectableText(
                      'Clave RTMP: ${session.apiKey}/${session.token}',
                    ),
                    const Text(
                      'La clave contiene un token temporal. No la publiques ni la compartas.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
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
                        label: Text(
                          _busy ? 'Terminando…' : 'Terminar HLS',
                        ),
                      ),
                    ] else
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _run(_service.goLive),
                        icon: const Icon(Icons.play_arrow),
                        label: Text(
                          _busy ? 'Iniciando…' : 'Iniciar HLS',
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}
