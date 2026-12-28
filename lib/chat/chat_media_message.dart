import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../network/satellite_data_mode.dart';

class ChatMediaMessage extends StatelessWidget {
  const ChatMediaMessage({
    super.key,
    required this.mediaType,
    required this.mediaUrl,
    this.thumbnailUrl,
    this.fileName,
    this.audioDurationMs = 0,
    this.audioWaveform = const [],
  });

  final String mediaType;
  final String? mediaUrl;
  final String? thumbnailUrl;
  final String? fileName;
  final int audioDurationMs;
  final List<double> audioWaveform;

  bool get _validUrl => mediaUrl != null &&
      Uri.tryParse(mediaUrl!)?.scheme == 'https';

  @override
  Widget build(BuildContext context) {
    if (!_validUrl) {
      return const ListTile(
        key: ValueKey('chat-media-unavailable'),
        leading: Icon(Icons.broken_image_outlined),
        title: Text('Archivo no disponible'),
      );
    }
    final url = mediaUrl!;
    switch (mediaType) {
      case 'image':
      case 'gif':
        return _ChatImageAttachment(url: url);
      case 'video':
        return _ChatVideoAttachment(
          key: const ValueKey('chat-media-video'),
          url: url,
          thumbnailUrl: thumbnailUrl,
          fileName: fileName,
        );
      case 'audio':
        return _ChatRemoteAudioPlayer(
          url: url,
          durationMs: audioDurationMs,
          waveform: audioWaveform,
        );
      case 'document':
        return InkWell(
          key: const ValueKey('chat-media-document'),
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final opened = await launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            );
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('No se pudo abrir el documento.')),
              );
            }
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: 190, maxWidth: 260),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.insert_drive_file_outlined, size: 30),
              const SizedBox(width: 10),
              Expanded(child: Text(
                fileName?.trim().isNotEmpty == true ? fileName! : 'Documento',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              )),
              const SizedBox(width: 8),
              const Icon(Icons.download_outlined),
            ]),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

class _ChatImageAttachment extends StatefulWidget {
  const _ChatImageAttachment({required this.url});

  final String url;

  @override
  State<_ChatImageAttachment> createState() => _ChatImageAttachmentState();
}

class _ChatImageAttachmentState extends State<_ChatImageAttachment> {
  bool _allowConstrainedDownload = false;

  @override
  void initState() {
    super.initState();
    SatelliteDataMode.isConstrained.addListener(_handleDataModeChanged);
  }

  void _handleDataModeChanged() {
    if (SatelliteDataMode.isConstrained.value) {
      _allowConstrainedDownload = false;
    }
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _ChatImageAttachment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _allowConstrainedDownload = false;
    }
  }

  @override
  void dispose() {
    SatelliteDataMode.isConstrained.removeListener(_handleDataModeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final constrained = SatelliteDataMode.isConstrained.value;
    if (constrained && !_allowConstrainedDownload) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 240,
          height: 144,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.image_not_supported_outlined),
              const SizedBox(height: 6),
              const Text('Imagen pausada para ahorrar datos'),
              TextButton(
                onPressed: () => setState(() => _allowConstrainedDownload = true),
                child: const Text('Cargar imagen'),
              ),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        widget.url,
        key: const ValueKey('chat-media-image'),
        width: 240,
        height: 220,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const SizedBox(
          width: 220,
          height: 90,
          child: Center(child: Icon(Icons.broken_image_outlined)),
        ),
      ),
    );
  }
}

class _ChatVideoAttachment extends StatefulWidget {
  const _ChatVideoAttachment({
    super.key,
    required this.url,
    this.thumbnailUrl,
    this.fileName,
  });
  final String url;
  final String? thumbnailUrl;
  final String? fileName;

  @override
  State<_ChatVideoAttachment> createState() => _ChatVideoAttachmentState();
}

class _ChatVideoAttachmentState extends State<_ChatVideoAttachment> {
  VideoPlayerController? _controller;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    SatelliteDataMode.isConstrained.addListener(_handleDataModeChanged);
  }

  void _handleDataModeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _ChatVideoAttachment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      unawaited(_disposeController());
    }
  }

  Future<void> _disposeController() async {
    final old = _controller;
    _controller = null;
    if (old != null) await old.dispose();
  }

  Future<void> _toggle() async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; });
    try {
      var player = _controller;
      if (player == null) {
        player = VideoPlayerController.networkUrl(Uri.parse(widget.url));
        _controller = player;
        await player.initialize();
        await player.setLooping(false);
      }
      if (player.value.isPlaying) {
        await player.pause();
      } else {
        if (player.value.position >= player.value.duration) {
          await player.seekTo(Duration.zero);
        }
        await player.play();
      }
    } catch (_) {
      _error = 'No se pudo reproducir el video.';
      await _disposeController();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    SatelliteDataMode.isConstrained.removeListener(_handleDataModeChanged);
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _controller;
    final constrained = SatelliteDataMode.isConstrained.value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260, maxHeight: 210),
        child: AspectRatio(
          aspectRatio: player?.value.isInitialized == true
              ? player!.value.aspectRatio
              : 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            if (player?.value.isInitialized == true)
              VideoPlayer(player!)
            else if (!constrained &&
                widget.thumbnailUrl != null &&
                Uri.tryParse(widget.thumbnailUrl!)?.scheme == 'https')
              Image.network(
                widget.thumbnailUrl!,
                key: const ValueKey('chat-video-thumbnail'),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const ColoredBox(
                  color: Colors.black12,
                  child: Icon(Icons.video_file_outlined, size: 42),
                ),
              )
            else
              ColoredBox(
                color: Colors.black12,
                child: Center(
                  child: Text(
                    constrained ? 'Video: descarga bajo demanda' : 'Video',
                    key: const ValueKey('chat-video-data-saver-label'),
                  ),
                ),
              ),
            Center(child: IconButton(
              tooltip: player?.value.isPlaying == true ? 'Pausar video' : 'Reproducir video',
              onPressed: _loading ? null : _toggle,
              iconSize: 54,
              color: Colors.white,
              icon: _loading
                  ? const CircularProgressIndicator()
                  : Icon(player?.value.isPlaying == true
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill),
            )),
            if (_error != null)
              Positioned(left: 8, right: 8, bottom: 6,
                child: Text(_error!, style: const TextStyle(color: Colors.white, backgroundColor: Colors.black54))),
          ]),
        ),
      ),
    );
  }
}

class _ChatRemoteAudioPlayer extends StatefulWidget {
  const _ChatRemoteAudioPlayer({
    required this.url,
    required this.durationMs,
    required this.waveform,
  });
  final String url;
  final int durationMs;
  final List<double> waveform;

  @override
  State<_ChatRemoteAudioPlayer> createState() => _ChatRemoteAudioPlayerState();
}

class _ChatRemoteAudioPlayerState extends State<_ChatRemoteAudioPlayer> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  String? _loadedUrl;
  Duration _position = Duration.zero;
  Duration? _duration;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.playerStateStream.listen((_) {
      if (mounted) setState(() {});
    });
    _positionSub = _player.positionStream.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _durationSub = _player.durationStream.listen((value) {
      if (mounted && value != null) setState(() => _duration = value);
    });
  }

  @override
  void didUpdateWidget(covariant _ChatRemoteAudioPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _loadedUrl = null;
      unawaited(_player.stop());
    }
  }

  Future<void> _toggle() async {
    setState(() { _loading = true; _error = null; });
    try {
      if (_loadedUrl != widget.url) {
        await _player.setUrl(widget.url);
        _loadedUrl = widget.url;
      }
      if (_player.playing) {
        await _player.pause();
      } else {
        if (_player.processingState == ProcessingState.completed) {
          await _player.seek(Duration.zero);
        }
        unawaited(_player.play());
      }
    } catch (_) {
      _error = 'No se pudo reproducir la nota de voz.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _time(Duration value) =>
      '${(value.inMinutes).toString().padLeft(2, '0')}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _stateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = _duration ?? Duration(milliseconds: widget.durationMs);
    final fraction = duration.inMilliseconds <= 0 ? 0.0 :
      (_position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0).toDouble();
    final bars = widget.waveform.isEmpty ? List<double>.filled(20, .2) : widget.waveform;
    return Container(
      key: const ValueKey('chat-remote-voice-player'),
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: _player.playing ? 'Pausar nota de voz' : 'Reproducir nota de voz',
          onPressed: _loading ? null : _toggle,
          icon: _loading
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(_player.playing ? Icons.pause : Icons.play_arrow),
        ),
        SizedBox(
          width: 92,
          height: 30,
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            for (var i = 0; i < bars.length; i++)
              Expanded(child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: .7),
                child: Container(
                  height: 4 + bars[i].clamp(0.0, 1.0) * 24,
                  decoration: BoxDecoration(
                    color: i / bars.length <= fraction
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              )),
          ]),
        ),
        const SizedBox(width: 6),
        Text(_time(duration), style: Theme.of(context).textTheme.labelSmall),
        if (_error != null) const Icon(Icons.error_outline, size: 16),
      ]),
    );
  }
}
