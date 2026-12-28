import 'package:flutter/services.dart';

/// Explicit Android-only controls for requesting an internet satellite network.
/// This is intentionally not invoked automatically: callers should request it
/// only after the user chooses satellite connectivity.
class SatelliteNetworkService {
  SatelliteNetworkService._();

  static const MethodChannel _channel = MethodChannel(
    'com.omnistudio.omnistudioFlutterPrototype/satellite',
  );

  static Future<bool> bindSatelliteNetwork() async =>
      await _channel.invokeMethod<bool>('bindSatelliteNetwork') ?? false;

  static Future<bool> isSatelliteConnected() async =>
      await _channel.invokeMethod<bool>('isSatelliteConnected') ?? false;

  static Future<void> unbindSatelliteNetwork() =>
      _channel.invokeMethod<void>('unbindSatelliteNetwork');
}
