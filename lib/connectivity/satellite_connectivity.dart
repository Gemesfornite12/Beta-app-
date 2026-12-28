import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';

/// True when the platform reports a carrier-provided satellite transport.
/// This is informational; it does not prove internet access or carrier eligibility.
bool hasCarrierSatelliteConnectivity(List<ConnectivityResult> results) =>
    results.contains(ConnectivityResult.satellite);

/// Propagates the current network classification to UI features that can defer
/// bandwidth-heavy work while the device reports a constrained satellite link.
class SatelliteConnectivityScope extends InheritedWidget {
  const SatelliteConnectivityScope({
    super.key,
    required this.isSatellite,
    required super.child,
  });

  final bool isSatellite;

  static bool isSatelliteOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SatelliteConnectivityScope>()
          ?.isSatellite ?? false;

  @override
  bool updateShouldNotify(SatelliteConnectivityScope oldWidget) =>
      isSatellite != oldWidget.isSatellite;
}
