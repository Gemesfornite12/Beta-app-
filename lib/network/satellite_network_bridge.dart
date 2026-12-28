import 'package:flutter/services.dart';

/// Opt-in bridge for binding Flutter's process to an available satellite link.
///
/// Call [bindSatelliteNetwork] only when the user chooses satellite mode.
/// Android 15+ and an already-available satellite network are required.
class SatelliteNetworkBridge {
  SatelliteNetworkBridge._();

  static const MethodChannel _channel = MethodChannel(
    'com.omnistudio.omnistudioFlutterPrototype/satellite',
  );

  static Future<bool> bindSatelliteNetwork() async {
    return await _channel.invokeMethod<bool>('bindSatelliteNetwork') ?? false;
  }

  static Future<bool> isSatelliteConnected() async {
    return await _channel.invokeMethod<bool>('isSatelliteConnected') ?? false;
  }

  static Future<bool> unbindSatelliteNetwork() async {
    return await _channel.invokeMethod<bool>('unbindSatelliteNetwork') ?? false;
  }
}
