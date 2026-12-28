import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/network/satellite_connectivity.dart';

void main() {
  group('isSatelliteConnectivity', () {
    test('recognizes a carrier satellite transport', () {
      expect(
        isSatelliteConnectivity(const [ConnectivityResult.mobile, ConnectivityResult.satellite]),
        isTrue,
      );
    });

    test('does not classify ordinary mobile or Wi-Fi as satellite', () {
      expect(isSatelliteConnectivity(const [ConnectivityResult.mobile]), isFalse);
      expect(isSatelliteConnectivity(const [ConnectivityResult.wifi]), isFalse);
      expect(isSatelliteConnectivity(const [ConnectivityResult.none]), isFalse);
    });
  });
}
