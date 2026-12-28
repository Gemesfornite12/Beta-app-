import 'package:connectivity_plus/connectivity_plus.dart';

/// True when the platform reports a carrier-provided constrained satellite link.
bool isSatelliteConnectivity(Iterable<ConnectivityResult> results) =>
    results.contains(ConnectivityResult.satellite);
