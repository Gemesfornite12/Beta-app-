import 'dart:async';

import 'package:flutter/services.dart';

/// Reports satellite/constrained-network state detected automatically by Android.
/// Android's manifest opt-in allows the OS to use a constrained satellite link
/// when it is the only available network; this bridge only reports its state.
class SatelliteNetworkBridge {
  SatelliteNetworkBridge._();

  static const MethodChannel _channel = MethodChannel(
    'com.omnistudio.omnistudioFlutterPrototype/satellite',
  );
  static const EventChannel _events = EventChannel(
    'com.omnistudio.omnistudioFlutterPrototype/satellite/events',
  );

  /// Emits true when Android detects an Internet satellite/constrained network.
  static Stream<bool> get satelliteModeChanges =>
      _events.receiveBroadcastStream().map((event) => event == true).distinct();

  /// Starts monitoring; Android also starts it automatically with the Flutter engine.
  static Future<bool> startSatelliteMonitoring() async {
    return await _channel.invokeMethod<bool>('startSatelliteMonitoring') ?? false;
  }

  static Future<bool> isSatelliteConnected() async {
    return await _channel.invokeMethod<bool>('isSatelliteConnected') ?? false;
  }

  static Future<bool> stopSatelliteMonitoring() async {
    return await _channel.invokeMethod<bool>('stopSatelliteMonitoring') ?? false;
  }

  @Deprecated('Monitoring starts automatically; use startSatelliteMonitoring if needed.')
  static Future<bool> bindSatelliteNetwork() => startSatelliteMonitoring();

  @Deprecated('Use stopSatelliteMonitoring.')
  static Future<bool> unbindSatelliteNetwork() => stopSatelliteMonitoring();
}
