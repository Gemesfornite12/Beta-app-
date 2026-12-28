import 'package:flutter/foundation.dart';

/// App-wide signal for data-saving behavior while Android reports a constrained link.
class SatelliteDataMode {
  SatelliteDataMode._();

  static final ValueNotifier<bool> isConstrained = ValueNotifier<bool>(false);

  static void update(bool active) {
    if (isConstrained.value != active) {
      isConstrained.value = active;
    }
  }
}
