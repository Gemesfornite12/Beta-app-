import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Small seam around platform video playback so the actual playback flow can be
/// exercised with a deterministic in-memory controller in widget tests.
abstract interface class ChatVideoController {
  bool get isInitialized;
  bool get isPlaying;
  double get aspectRatio;
  String? get error;
  Widget buildVideo();
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
  Future<void> dispose();
}

abstract interface class ChatVideoControllerFactory {
  ChatVideoController create(Uri source);
}

class PlatformChatVideoControllerFactory implements ChatVideoControllerFactory {
  const PlatformChatVideoControllerFactory();

  @override
  ChatVideoController create(Uri source) => _PlatformChatVideoController(source);
}

class _PlatformChatVideoController implements ChatVideoController {
  _PlatformChatVideoController(Uri source)
      : _controller = VideoPlayerController.networkUrl(source);

  final VideoPlayerController _controller;

  @override
  bool get isInitialized => _controller.value.isInitialized;
  @override
  bool get isPlaying => _controller.value.isPlaying;
  @override
  double get aspectRatio => _controller.value.aspectRatio;
  @override
  String? get error => _controller.value.hasError
      ? (_controller.value.errorDescription ?? 'No se pudo reproducir el video.')
      : null;
  @override
  Widget buildVideo() => VideoPlayer(_controller);
  @override
  Future<void> initialize() => _controller.initialize();
  @override
  Future<void> play() => _controller.play();
  @override
  Future<void> pause() => _controller.pause();
  @override
  void addListener(VoidCallback listener) => _controller.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => _controller.removeListener(listener);
  @override
  Future<void> dispose() => _controller.dispose();
}

/// Inline network playback for a Chat video attachment. Playback starts only
/// after the user taps the real uploaded video preview.
class ChatVideoPlayer extends StatefulWidget {
  const ChatVideoPlayer({
    super.key,
    required this.source,
    required this.thumbnailUrl,
    this.controllerFactory = const PlatformChatVideoControllerFactory(),
  });

  final Uri source;
  final String? thumbnailUrl;
  final ChatVideoControllerFactory controllerFactory;

  @override
  State<ChatVideoPlayer> createState() => _ChatVideoPlayerState();
}

class _ChatVideoPlayerState extends State<ChatVideoPlayer> {
  late final ChatVideoController _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = widget.controllerFactory.create(widget.source);
    _controller.addListener(_onChanged);
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _controller.error;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _controller.error ?? 'No se pudo cargar el video.';
      });
    }
  }

  void _onChanged() {
    if (!mounted) return;
    final error = _controller.error;
    if (error != _error) setState(() => _error = error);
  }

  Future<void> _togglePlayback() async {
    try {
      if (_controller.isPlaying) {
        await _controller.pause();
      } else {
        await _controller.play();
      }
      if (mounted) setState(() => _error = _controller.error);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo reproducir el video.');
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        key: ValueKey('chat-video-loading'),
        height: 190,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return SizedBox(
        key: const ValueKey('chat-video-error'),
        height: 190,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline),
            const SizedBox(height: 6),
            Text(_error!, textAlign: TextAlign.center),
          ]),
        ),
      );
    }
    final ratio = _controller.aspectRatio.isFinite && _controller.aspectRatio > 0
        ? _controller.aspectRatio
        : 16 / 9;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(alignment: Alignment.center, children: [
        AspectRatio(
          key: const ValueKey('chat-video-surface'),
          aspectRatio: ratio,
          child: _controller.buildVideo(),
        ),
        IconButton.filledTonal(
          key: const ValueKey('chat-video-play-pause'),
          tooltip: _controller.isPlaying ? 'Pausar video' : 'Reproducir video',
          onPressed: _togglePlayback,
          icon: Icon(_controller.isPlaying ? Icons.pause : Icons.play_arrow),
        ),
      ]),
    );
  }
}
