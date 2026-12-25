/// Compatibility facade for packages that still import flutter_webrtc.
///
/// Stream's Flutter plugin is the sole native WebRTC implementation in this
/// application. Re-exporting its API keeps Metered and app call sites on the
/// same Dart types and the same Android/iOS native engine.
export 'package:stream_webrtc_flutter/stream_webrtc_flutter.dart';
