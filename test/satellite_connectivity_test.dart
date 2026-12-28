import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/connectivity/satellite_connectivity.dart';

void main() {
  test('detects satellite even when reported with mobile transport', () {
    expect(
      hasCarrierSatelliteConnectivity(const [
        ConnectivityResult.mobile,
        ConnectivityResult.satellite,
      ]),
      isTrue,
    );
  });

  test('does not classify other transports as satellite', () {
    expect(hasCarrierSatelliteConnectivity(const [ConnectivityResult.mobile]), isFalse);
    expect(hasCarrierSatelliteConnectivity(const [ConnectivityResult.wifi]), isFalse);
    expect(hasCarrierSatelliteConnectivity(const [ConnectivityResult.none]), isFalse);
  });
}
