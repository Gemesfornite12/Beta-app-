import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

/// Extracts a maximum of eight frames on-device and sends only those frames
/// to the staging Sara Worker. The source video and frames are not uploaded
/// to storage or persisted by this screen.
class SaraVideoAnalysisScreen extends StatefulWidget {
  SaraVideoAnalysisScreen({
    super.key,
    this.baseUri,
    this.client,
    this.tokenProvider,
    ImagePicker? picker,
  }) : picker = picker ?? ImagePicker();

  static const String apiBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev',
  );

  final Uri? baseUri;
  final http.Client? client;
  final Future<String> Function()? tokenProvider;
  final ImagePicker picker;

  @override
  State<SaraVideoAnalysisScreen> createState() => _SaraVideoAnalysisScreenState();
}

class _SaraVideoAnalysisScreenState extends State<SaraVideoAnalysisScreen> {
  late final Uri _baseUri = widget.baseUri ?? Uri.parse(SaraVideoAnalysisScreen.apiBaseUrl);
  late final http.Client _client = widget.client ?? http.Client();
  final _instructions = TextEditingController(
    text: 'Describe el vídeo en orden cronológico y resume las escenas y acciones importantes.',
  );
  XFile? _video;
  Duration? _duration;
  String? _analysis;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _instructions.dispose();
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
    if (user == null) throw StateError('Inicia sesión para usar Sara.');
    final value = await user.getIdToken();
    if (value == null || value.isEmpty) throw StateError('No se pudo validar tu sesión.');
    return value;
  }

  Future<void> _pickVideo() async {
    try {
      final selected = await widget.picker.pickVideo(source: ImageSource.gallery);
      if (selected == null || !mounted) return;
      final controller = VideoPlayerController.file(File(selected.path));
      try {
        await controller.initialize().timeout(const Duration(seconds: 30));
        final duration = controller.value.duration;
        if (duration <= Duration.zero) throw StateError('El vídeo no tiene una duración válida.');
        if (!mounted) return;
        setState(() {
          _video = selected;
          _duration = duration;
          _analysis = null;
          _error = null;
        });
      } finally {
        await controller.dispose();
      }
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    }
  }

  String _safeError(Object error) =>
      error.toString().replaceFirst('Bad state: ', '').replaceFirst('Exception: ', '');

  List<int> _sampleTimes(int durationMs) {
    final safeDuration = durationMs > 1 ? durationMs - 1 : 1;
    final count = safeDuration < 8 ? safeDuration : 8;
    if (count <= 1) return [0];
    return List<int>.generate(
      count,
      (index) => ((safeDuration * index) / (count - 1)).round(),
    ).toSet().toList()..sort();
  }

  Future<List<Map<String, dynamic>>> _extractFrames(XFile video) async {
    final durationMs = _duration?.inMilliseconds ?? 0;
    if (durationMs <= 0) throw StateError('No se pudo leer la duración del vídeo.');
    final frames = <Map<String, dynamic>>[];
    for (final timeMs in _sampleTimes(durationMs)) {
      final bytes = await VideoThumbnail.thumbnailData(
        video: video.path,
        imageFormat: ImageFormat.JPEG,
        timeMs: timeMs,
        maxWidth: 640,
        quality: 72,
      );
      if (bytes == null || bytes.isEmpty) {
        throw StateError('No se pudo extraer el fotograma en ${timeMs}ms.');
      }
      frames.add({
        'timestamp_ms': timeMs,
        'image_data_url': 'data:image/jpeg;base64,${base64Encode(bytes)}',
      });
    }
    if (frames.isEmpty || frames.length > 8) {
      throw StateError('No se pudieron preparar los fotogramas del vídeo.');
    }
    return frames;
  }

  Future<void> _analyze() async {
    final video = _video;
    if (video == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _analysis = null;
    });
    try {
      if (_baseUri.scheme != 'https' ||
          !const {'ai-agent-ultimate.gonzalez24029.workers.dev', 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev'}.contains(_baseUri.host) ||
          _baseUri.port != 443 ||
          _baseUri.userInfo.isNotEmpty ||
          _baseUri.hasQuery ||
          _baseUri.hasFragment) {
        throw StateError('El análisis de vídeo solo permite los Workers oficiales de Sara.');
      }
      final frames = await _extractFrames(video);
      final token = await _token();
      final response = await _client.post(
        _baseUri.resolve('/v1/video/analyze'),
        headers: {
          'accept': 'application/json',
          'content-type': 'application/json',
          'authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'instructions': _instructions.text.trim(),
          'frames': frames,
        }),
      ).timeout(const Duration(seconds: 120));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw StateError('Sara devolvió una respuesta inválida.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final code = decoded['error'] is String ? decoded['error'] as String : 'request_failed';
        throw StateError('Sara respondió: $code (${response.statusCode}).');
      }
      final answer = decoded['analysis'];
      if (answer is! String || answer.trim().isEmpty) {
        throw StateError('Sara no devolvió un análisis.');
      }
      if (mounted) setState(() => _analysis = answer);
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sara · Analizar vídeo')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Sara analiza hasta 8 fotogramas seleccionados del vídeo. '
                'El audio no se analiza y el vídeo original ni los fotogramas se guardan en el servidor.',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const ValueKey('sara-video-pick'),
                onPressed: _busy ? null : _pickVideo,
                icon: const Icon(Icons.video_library_outlined),
                label: Text(_video == null ? 'Elegir vídeo' : 'Cambiar vídeo'),
              ),
              if (_video != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${_video!.name} · ${_formatDuration(_duration ?? Duration.zero)}',
                  key: const ValueKey('sara-video-selected'),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('sara-video-instructions'),
                  controller: _instructions,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: '¿Qué quieres que revise Sara?',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('sara-video-analyze'),
                  onPressed: _busy ? null : _analyze,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(_busy ? 'Analizando fotogramas…' : 'Analizar con Sara'),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, key: const ValueKey('sara-video-error'),
                    style: const TextStyle(color: Colors.redAccent)),
              ],
              if (_analysis != null) ...[
                const SizedBox(height: 20),
                const Text('Análisis de Sara',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SelectableText(_analysis!, key: const ValueKey('sara-video-analysis')),
              ],
            ],
          ),
        ),
      );
}
