import 'package:connectivity_plus/connectivity_plus.dart';

/// True when the platform reports a carrier-provided satellite transport.
/// This is informational; it does not prove internet access or carrier eligibility.
bool hasCarrierSatelliteConnectivity(List<ConnectivityResult> results) =>
    results.contains(ConnectivityResult.satellite);
