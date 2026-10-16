import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'chat_repository.dart';

class ChatVoiceRecording {
  const ChatVoiceRecording({
    required this.filePath,
    required this.mimeType,
    required this.durationMs,
    required this.waveform,
  });

  final String filePath;
  final String mimeType;
  final int durationMs;
  final List<double> waveform;
}

abstract interface class ChatVoiceRecorder {
  Stream<double> get amplitudes;
  Future<void> start();
  Future<void> pause();
  Future<void> resume();
  Future<ChatVoiceRecording> stop({required int durationMs, required List<double> waveform});
  Future<void> cancel();
  Future<void> dispose();
}

typedef ChatVoiceRecorderFactory = ChatVoiceRecorder Function();
typedef SendChatVoiceNote = Future<void> Function(ChatVoiceRecording recording);

/// Device recorder tries the Beta-preferred OGG/Opus encoder first, with a true
/// AAC/M4A fallback on devices whose native recorder does not support Opus.
class DeviceChatVoiceRecorder implements ChatVoiceRecorder {
  DeviceChatVoiceRecorder({AudioRecorder? recorder}) : _nativeRecorder = recorder;

  AudioRecorder? _nativeRecorder;
  AudioRecorder get _recorder => _nativeRecorder ??= AudioRecorder();
  final StreamController<double> _amplitudes = StreamController<double>.broadcast();
  StreamSubscription<Amplitude>? _nativeAmplitudeSubscription;
  String? _filePath;
  String? _mimeType;
  bool _disposed = false;

  @override
  Stream<double> get amplitudes => _amplitudes.stream;

  @override
  Future<void> start() async {
    if (_disposed) throw StateError('La grabadora ya fue cerrada.');
    if (!await _recorder.hasPermission()) {
      throw StateError('Permite el acceso al micrófono para grabar una nota de voz.');
    }
    final directory = await getTemporaryDirectory();
    final stem = 'voice-${DateTime.now().microsecondsSinceEpoch}';
    final supportsOpus = await _recorder.isEncoderSupported(AudioEncoder.opus);
    if (supportsOpus) {
      try {
        final path = '${directory.path}/$stem.ogg';
        await _recorder.start(
          const RecordConfig(encoder: AudioEncoder.opus, bitRate: 64000, sampleRate: 48000),
          path: path,
        );
        _filePath = path;
        _mimeType = 'audio/ogg';
      } catch (_) {
        await _recorder.cancel();
        await _startAac(directory.path, stem);
      }
    } else {
      await _startAac(directory.path, stem);
    }
    await _nativeAmplitudeSubscription?.cancel();
    _nativeAmplitudeSubscription = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 100))
        .listen((amplitude) {
      final normalized = ((amplitude.current + 60) / 60).clamp(0.08, 1.0).toDouble();
      if (!_amplitudes.isClosed) _amplitudes.add(normalized);
    });
  }

  Future<void> _startAac(String directory, String stem) async {
    final path = '$directory/$stem.m4a';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100),
      path: path,
    );
    _filePath = path;
    _mimeType = 'audio/mp4';
  }

  @override
  Future<void> pause() => _recorder.pause();

  @override
  Future<void> resume() => _recorder.resume();

  @override
  Future<ChatVoiceRecording> stop({required int durationMs, required List<double> waveform}) async {
    final path = _filePath;
    final mime = _mimeType;
    if (path == null || mime == null) throw StateError('No hay una grabación activa.');
    await _nativeAmplitudeSubscription?.cancel();
    _nativeAmplitudeSubscription = null;
    await _recorder.stop();
    final file = File(path);
    if (!await file.exists() || await file.length() == 0) {
      await file.delete().catchError((_) => file);
      _filePath = null;
      _mimeType = null;
      throw StateError('No se generó un audio válido; mantén para grabar un poco más.');
    }
    _filePath = null;
    _mimeType = null;
    return ChatVoiceRecording(
      filePath: path,
      mimeType: mime,
      durationMs: durationMs,
      waveform: List<double>.unmodifiable(waveform),
    );
  }

  @override
  Future<void> cancel() async {
    await _nativeAmplitudeSubscription?.cancel();
    _nativeAmplitudeSubscription = null;
    final path = _filePath;
    _filePath = null;
    _mimeType = null;
    final nativeRecorder = _nativeRecorder;
    if (nativeRecorder != null && path != null) await nativeRecorder.cancel();
    if (path != null) await File(path).delete().catchError((_) => File(path));
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await cancel();
    final nativeRecorder = _nativeRecorder;
    _nativeRecorder = null;
    if (nativeRecorder != null) await nativeRecorder.dispose();
    await _amplitudes.close();
  }
}

/// WhatsApp-like composer: hold to record, slide left to discard, slide up to
/// lock, pause/resume, preview playback, then explicitly send the uploaded note.
class ChatVoiceNoteComposer extends StatefulWidget {
  const ChatVoiceNoteComposer({
    super.key,
    required this.enabled,
    required this.busy,
    required this.onSend,
    this.recorderFactory,
  });

  final bool enabled;
  final bool busy;
  final SendChatVoiceNote onSend;
  final ChatVoiceRecorderFactory? recorderFactory;

  @override
  State<ChatVoiceNoteComposer> createState() => _ChatVoiceNoteComposerState();
}

class _ChatVoiceNoteComposerState extends State<ChatVoiceNoteComposer> {
  late final ChatVoiceRecorder _recorder =
      widget.recorderFactory?.call() ?? DeviceChatVoiceRecorder();
  final Stopwatch _stopwatch = Stopwatch();
  final List<double> _waveform = <double>[];
  AudioPlayer? _previewPlayer;
  StreamSubscription<double>? _amplitudeSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<Duration>? _previewPositionSubscription;
  StreamSubscription<Duration?>? _previewDurationSubscription;
  Timer? _clock;
  ChatVoiceRecording? _preview;
  Duration _elapsed = Duration.zero;
  Duration _previewPosition = Duration.zero;
  Duration? _previewDuration;
  String? _error;
  bool _starting = false;
  bool _recording = false;
  bool _paused = false;
  bool _locked = false;
  bool _cancelArmed = false;
  bool _sending = false;
  int? _pointer;
  Offset? _pointerOrigin;
  Future<void>? _startOperation;

  @override
  void initState() {
    super.initState();
    _amplitudeSubscription = _recorder.amplitudes.listen((value) {
      if (!mounted) return;
      setState(() {
        _waveform.add(value.clamp(0.0, 1.0).toDouble());
        if (_waveform.length > 48) _waveform.removeAt(0);
      });
    });
  }

  AudioPlayer _ensurePreviewPlayer() {
    final existing = _previewPlayer;
    if (existing != null) return existing;
    final created = AudioPlayer();
    _previewPlayer = created;
    _playerStateSubscription = created.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        unawaited(created.seek(Duration.zero));
      }
      if (mounted) setState(() {});
    });
    _previewPositionSubscription = created.positionStream.listen((position) {
      if (mounted && _preview != null) setState(() => _previewPosition = position);
    });
    _previewDurationSubscription = created.durationStream.listen((duration) {
      if (mounted && duration != null) setState(() => _previewDuration = duration);
    });
    return created;
  }

  @override
  void dispose() {
    _clock?.cancel();
    _amplitudeSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _previewPositionSubscription?.cancel();
    _previewDurationSubscription?.cancel();
    final player = _previewPlayer;
    if (player != null) unawaited(player.dispose());
    final preview = _preview;
    if (preview != null) unawaited(File(preview.filePath).delete().catchError((_) => File(preview.filePath)));
    unawaited(_recorder.dispose());
    super.dispose();
  }

  Future<void> _beginRecording() async {
    if (_recording || _starting || _preview != null || widget.busy) return;
    setState(() {
      _starting = true;
      _error = null;
      _cancelArmed = false;
      _locked = false;
      _waveform.clear();
      _elapsed = Duration.zero;
    });
    try {
      await _recorder.start();
      if (!mounted) {
        await _recorder.cancel();
        return;
      }
      _stopwatch
        ..reset()
        ..start();
      setState(() {
        _starting = false;
        _recording = true;
      });
      _clock = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (mounted && _stopwatch.isRunning) setState(() => _elapsed = _stopwatch.elapsed);
      });
    } catch (error) {
      if (mounted) setState(() { _starting = false; _error = error.toString(); });
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled || widget.busy || _preview != null || _recording || _starting) return;
    _pointer = event.pointer;
    _pointerOrigin = event.position;
    _startOperation = _beginRecording();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointer != event.pointer || (!_recording && !_starting) || _locked) return;
    final origin = _pointerOrigin;
    if (origin == null) return;
    final delta = event.position - origin;
    if (delta.dx < -92) {
      setState(() => _cancelArmed = true);
    } else if (delta.dy < -86 && !_cancelArmed) {
      setState(() => _locked = true);
    }
  }

  Future<void> _onPointerUp(PointerEvent event) async {
    if (_pointer != event.pointer) return;
    _pointer = null;
    if (_startOperation != null) await _startOperation;
    if (!mounted || !_recording) return;
    if (_cancelArmed) {
      await _discardRecording();
    } else if (!_locked) {
      await _finishRecording();
    }
    _pointerOrigin = null;
  }

  Future<void> _onPointerCancel(PointerCancelEvent event) async {
    if (_pointer != event.pointer) return;
    _pointer = null;
    if (_startOperation != null) await _startOperation;
    if (mounted && _recording && !_locked) await _discardRecording();
    _pointerOrigin = null;
  }

  Future<void> _finishRecording() async {
    if (!_recording) return;
    _clock?.cancel();
    _stopwatch.stop();
    try {
      final recording = await _recorder.stop(
        durationMs: _stopwatch.elapsedMilliseconds,
        waveform: _waveform,
      );
      if (!mounted) {
        await File(recording.filePath).delete().catchError((_) => File(recording.filePath));
        return;
      }
      await _ensurePreviewPlayer().setFilePath(recording.filePath);
      setState(() {
        _preview = recording;
        _recording = false;
        _starting = false;
        _paused = false;
        _elapsed = Duration(milliseconds: recording.durationMs);
        _previewDuration = Duration(milliseconds: recording.durationMs);
        _previewPosition = Duration.zero;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() { _recording = false; _starting = false; _error = error.toString(); });
    }
  }

  Future<void> _discardRecording() async {
    _clock?.cancel();
    _stopwatch.stop();
    await _recorder.cancel();
    if (mounted) setState(() { _recording = false; _starting = false; _cancelArmed = false; _error = null; });
  }

  Future<void> _togglePause() async {
    if (!_recording) return;
    try {
      if (_paused) {
        await _recorder.resume();
        _stopwatch.start();
      } else {
        await _recorder.pause();
        _stopwatch.stop();
      }
      if (mounted) setState(() => _paused = !_paused);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _togglePreview() async {
    try {
      final player = _ensurePreviewPlayer();
      if (player.playing) {
        await player.pause();
      } else {
        if (_previewPosition >= (_previewDuration ?? Duration.zero)) {
          await player.seek(Duration.zero);
        }
        unawaited(player.play());
      }
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo reproducir la vista previa: $error');
    }
  }

  Future<void> _discardPreview() async {
    final previous = _preview;
    await _previewPlayer?.stop();
    if (previous != null) await File(previous.filePath).delete().catchError((_) => File(previous.filePath));
    if (mounted) setState(() { _preview = null; _previewDuration = null; _previewPosition = Duration.zero; _waveform.clear(); _error = null; });
  }

  Future<void> _sendPreview() async {
    final recording = _preview;
    if (recording == null || _sending || widget.busy) return;
    setState(() { _sending = true; _error = null; });
    try {
      await widget.onSend(recording);
      await _previewPlayer?.stop();
      await File(recording.filePath).delete().catchError((_) => File(recording.filePath));
      if (mounted) setState(() { _preview = null; _previewDuration = null; _previewPosition = Duration.zero; _waveform.clear(); });
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo enviar la nota de voz: $error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_preview case final preview?) return _buildPreview(preview);
    if (_recording || _starting) return _buildRecordingControls();
    if (!widget.enabled) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Listener(
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerCancel,
        child: Semantics(
          button: true,
          label: 'Mantén presionado para grabar una nota de voz',
          child: Container(
            key: const ValueKey('chat-voice-hold-button'),
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFF40358F), borderRadius: BorderRadius.circular(24)),
            child: const Icon(Icons.mic, color: Colors.white),
          ),
        ),
      ),
      if (_error != null) _errorText,
    ]);
  }

  Widget _buildRecordingControls() => Column(mainAxisSize: MainAxisSize.min, children: [
    Row(mainAxisSize: MainAxisSize.min, children: [
      if (_locked) ...[
        IconButton(
          key: const ValueKey('chat-voice-cancel'),
          tooltip: 'Cancelar grabación',
          onPressed: _discardRecording,
          icon: const Icon(Icons.delete_outline),
        ),
        IconButton(
          key: const ValueKey('chat-voice-pause'),
          tooltip: _paused ? 'Continuar grabación' : 'Pausar grabación',
          onPressed: _togglePause,
          icon: Icon(_paused ? Icons.mic : Icons.pause),
        ),
        Text(_paused ? 'Pausada' : 'Grabando', style: const TextStyle(color: Colors.redAccent)),
        const SizedBox(width: 4),
        _Waveform(values: _waveform, playedFraction: null, key: const ValueKey('chat-voice-live-waveform')),
        Text(_formatDuration(_elapsed)),
        IconButton(
          key: const ValueKey('chat-voice-stop'),
          tooltip: 'Terminar y escuchar',
          onPressed: _finishRecording,
          icon: const Icon(Icons.stop_circle_outlined),
        ),
      ] else ...[
        const Icon(Icons.fiber_manual_record, color: Colors.redAccent, size: 18),
        const SizedBox(width: 4),
        Text(_starting ? 'Preparando' : _cancelArmed ? 'Suelta para cancelar' : _paused ? 'Pausada' : 'Grabando'),
        const SizedBox(width: 6),
        _Waveform(values: _waveform, playedFraction: null, key: const ValueKey('chat-voice-live-waveform')),
        const SizedBox(width: 4),
        Text(_formatDuration(_elapsed)),
        if (_paused)
          IconButton(onPressed: _togglePause, icon: const Icon(Icons.mic), tooltip: 'Continuar')
        else
          IconButton(
            key: const ValueKey('chat-voice-finish'),
            tooltip: 'Terminar y escuchar',
            onPressed: _starting ? null : _finishRecording,
            icon: const Icon(Icons.stop_circle_outlined),
          ),
      ],
    ]),
    if (_error != null) _errorText,
  ]);

  Widget _buildPreview(ChatVoiceRecording recording) => Column(mainAxisSize: MainAxisSize.min, children: [
    Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        key: const ValueKey('chat-voice-preview-play'),
        tooltip: _previewPlayer?.playing == true ? 'Pausar vista previa' : 'Reproducir vista previa',
        onPressed: _togglePreview,
        icon: Icon(_previewPlayer?.playing == true ? Icons.pause : Icons.play_arrow),
      ),
      _Waveform(
        values: recording.waveform,
        playedFraction: (_previewDuration?.inMilliseconds ?? 0) == 0
            ? 0
            : (_previewPosition.inMilliseconds / _previewDuration!.inMilliseconds).clamp(0, 1).toDouble(),
        key: const ValueKey('chat-voice-preview-waveform'),
      ),
      const SizedBox(width: 4),
      Text(_formatDuration(Duration(milliseconds: recording.durationMs))),
      IconButton(
        key: const ValueKey('chat-voice-discard'),
        tooltip: 'Eliminar nota de voz',
        onPressed: _sending || widget.busy ? null : _discardPreview,
        icon: const Icon(Icons.delete_outline),
      ),
      FilledButton.icon(
        key: const ValueKey('chat-voice-send'),
        onPressed: _sending || widget.busy ? null : _sendPreview,
        icon: _sending || widget.busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.send),
        label: Text(_sending || widget.busy ? 'Enviando…' : 'Enviar'),
      ),
    ]),
    if (_error != null) _errorText,
  ]);

  Widget get _errorText => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 11), maxLines: 2),
      );
}

class ChatVoiceNotePlayer extends StatefulWidget {
  const ChatVoiceNotePlayer({super.key, required this.message});
  final ChatMessage message;

  @override
  State<ChatVoiceNotePlayer> createState() => _ChatVoiceNotePlayerState();
}

class _ChatVoiceNotePlayerState extends State<ChatVoiceNotePlayer> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  bool _loading = false;
  String? _error;
  Duration _position = Duration.zero;
  Duration? _duration;
  String? _loadedUrl;

  @override
  void initState() {
    super.initState();
    _playerStateSubscription = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) unawaited(_player.seek(Duration.zero));
      if (mounted) setState(() {});
    });
    _positionSubscription = _player.positionStream.listen((position) {
      if (mounted) setState(() => _position = position);
    });
    _durationSubscription = _player.durationStream.listen((duration) {
      if (mounted && duration != null) setState(() => _duration = duration);
    });
  }

  @override
  void dispose() {
    _playerStateSubscription?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    final url = widget.message.mediaUrl;
    if (url == null || url.isEmpty) return;
    setState(() { _loading = true; _error = null; });
    try {
      if (_loadedUrl != url) {
        await _player.setUrl(url);
        _loadedUrl = url;
      }
      if (_player.playing) {
        await _player.pause();
      } else {
        if (_player.processingState == ProcessingState.completed) await _player.seek(Duration.zero);
        unawaited(_player.play());
      }
    } catch (error) {
      _error = 'No se pudo reproducir este audio: $error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final values = message.audioWaveform;
    final knownDuration = message.audioDurationMs;
    final duration = _duration ?? Duration(milliseconds: knownDuration);
    final playedFraction = duration.inMilliseconds <= 0
        ? 0.0
        : (_position.inMilliseconds / duration.inMilliseconds).clamp(0, 1).toDouble();
    return Container(
      key: ValueKey('chat-voice-note-${message.id}'),
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: const Color(0xFF171526), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconButton(
            key: ValueKey('chat-voice-play-${message.id}'),
            tooltip: _player.playing ? 'Pausar nota de voz' : 'Reproducir nota de voz',
            onPressed: _loading ? null : _toggle,
            icon: _loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_player.playing ? Icons.pause : Icons.play_arrow),
          ),
          Expanded(child: _Waveform(values: values, playedFraction: playedFraction, key: ValueKey('chat-voice-waveform-${message.id}'))),
          const SizedBox(width: 6),
          Text(_formatDuration(duration), style: const TextStyle(fontSize: 12)),
        ]),
        Text(message.text, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 11)),
      ]),
    );
  }
}

class _Waveform extends StatelessWidget {
  const _Waveform({super.key, required this.values, required this.playedFraction});
  final List<double> values;
  final double? playedFraction;

  @override
  Widget build(BuildContext context) {
    final bars = values.isEmpty ? List<double>.filled(24, 0.22) : values;
    final progress = playedFraction ?? 0;
    return SizedBox(
      width: 98,
      height: 30,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var index = 0; index < bars.length; index++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 0.8),
                child: Container(
                  height: 4 + bars[index].clamp(0.0, 1.0) * 24,
                  decoration: BoxDecoration(
                    color: bars.isNotEmpty && index / bars.length <= progress
                        ? const Color(0xFFB8AEFF)
                        : Colors.white54,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _formatDuration(Duration duration) {
  final totalSeconds = duration.inSeconds;
  return '${(totalSeconds ~/ 60).toString().padLeft(2, '0')}:${(totalSeconds % 60).toString().padLeft(2, '0')}';
}
