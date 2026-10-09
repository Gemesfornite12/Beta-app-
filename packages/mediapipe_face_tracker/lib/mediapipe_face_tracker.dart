import 'dart:async';

import 'package:flutter/services.dart';

class FacePoint {
  const FacePoint(this.x, this.y, [this.z = 0]);
  final double x;
  final double y;
  final double z;
}

class FaceTrackingResult {
  const FaceTrackingResult({required this.width, required this.height,
    required this.mirrored, required this.faces});
  final int width;
  final int height;
  final bool mirrored;
  final List<List<FacePoint>> faces;

  factory FaceTrackingResult.fromMap(Map<Object?, Object?> map) {
    final rawFaces = map['faces'] as List<Object?>? ?? const [];
    return FaceTrackingResult(
      width: map['width'] as int? ?? 0,
      height: map['height'] as int? ?? 0,
      mirrored: map['mirrored'] as bool? ?? false,
      faces: rawFaces.map((face) => (face as List<Object?>).map((point) {
        final values = point as List<Object?>;
        return FacePoint((values[0] as num).toDouble(), (values[1] as num).toDouble(),
            values.length > 2 ? (values[2] as num).toDouble() : 0);
      }).toList(growable: false)).toList(growable: false),
    );
  }
}

/// Native camera frames stay inside CameraX/MediaPipe; only small landmark
/// coordinate arrays cross the EventChannel to Flutter.
class FaceTrackerController {
  static const MethodChannel _methods = MethodChannel('omnistudio/face_tracker');
  static const EventChannel _events = EventChannel('omnistudio/face_tracker/events');
  Stream<FaceTrackingResult>? _results;
  int? _textureId;
  bool _disposed = false;

  int? get textureId => _textureId;
  Stream<FaceTrackingResult> get results => _results ??= _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => FaceTrackingResult.fromMap(event as Map<Object?, Object?>));

  Future<void> start() async {
    if (_disposed) throw StateError('FaceTrackerController already disposed');
    final response = await _methods.invokeMapMethod<Object?, Object?>('start');
    _textureId = response?['textureId'] as int?;
    if (_textureId == null) throw PlatformException(code: 'no_texture');
  }

  Future<void> stop() async {
    _textureId = null;
    if (_disposed) return;
    try {
      await _methods.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Flutter widget tests do not register a native camera plugin.
    }
  }

  Future<String?> capture() => _methods.invokeMethod<String>('capture');

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _textureId = null;
    try {
      await _methods.invokeMethod<void>('dispose');
    } on MissingPluginException {
      // Flutter widget tests do not register a native camera plugin.
    }
  }
}
