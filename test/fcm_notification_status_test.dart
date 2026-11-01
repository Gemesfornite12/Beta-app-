import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/notifications/fcm_notifications.dart';

void main() {
  group('notificationPermissionMessage', () {
    test('describes ready state without revealing the device token', () {
      final message = notificationPermissionMessage(NotificationPermissionResult.ready);
      expect(message, contains('no se envía ni se guarda'));
      expect(message, isNot(contains('device-secret-value'))); // No token value can leak into the UI.
    });

    test('distinguishes denied permission and pending APNs registration', () {
      expect(notificationPermissionMessage(NotificationPermissionResult.denied), contains('Permiso no concedido'));
      expect(notificationPermissionMessage(NotificationPermissionResult.waitingForApns), contains('APNs'));
      expect(notificationPermissionMessage(NotificationPermissionResult.unavailable), contains('no entregó un token'));
    });
  });
}
