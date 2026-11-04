import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/notifications/fcm_device_registration.dart';

const _worker = saraStagingWorkerUrl;
final _token = 'fcm-device-token-${List.filled(120, 'x').join()}';

void main() {
  test('registers Android token using Sara staging Worker and Firebase bearer', () async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response('{}', 200);
    });
    final registration = FcmDeviceRegistration(
      workerBaseUrl: _worker,
      client: client,
      platform: 'android',
    );

    await registration.setRegistration(
      action: 'register',
      firebaseIdToken: 'firebase-id-token',
      fcmToken: _token,
    );

    expect(captured!.method, 'POST');
    expect(captured!.url.toString(), '$_worker/v1/devices/push');
    expect(captured!.headers['Authorization'], 'Bearer firebase-id-token');
    expect(captured!.headers['Content-Type'], startsWith('application/json'));
    expect(jsonDecode(captured!.body), {
      'platform': 'android',
      'token': _token,
    });
    client.close();
  });

  test('unregisters iOS token using DELETE and sends only token', () async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response('{}', 200);
    });
    final registration = FcmDeviceRegistration(
      workerBaseUrl: _worker,
      client: client,
      platform: 'ios',
    );

    await registration.setRegistration(
      action: 'unregister',
      firebaseIdToken: 'firebase-id-token',
      fcmToken: _token,
    );

    expect(captured!.method, 'DELETE');
    expect(captured!.url.toString(), '$_worker/v1/devices/push');
    expect(captured!.headers['Authorization'], 'Bearer firebase-id-token');
    expect(jsonDecode(captured!.body), {'token': _token});
    client.close();
  });

  test('rejects non-staging hosts and malformed URLs before HTTP', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 200);
    });
    final cases = [
      FcmDeviceRegistration(workerBaseUrl: '', client: client, platform: 'android'),
      FcmDeviceRegistration(workerBaseUrl: 'http://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev', client: client, platform: 'android'),
      FcmDeviceRegistration(workerBaseUrl: 'https://example.com', client: client, platform: 'android'),
      FcmDeviceRegistration(workerBaseUrl: 'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev/path', client: client, platform: 'android'),
      FcmDeviceRegistration(workerBaseUrl: _worker, client: client, platform: 'unsupported'),
    ];

    for (final registration in cases) {
      await expectLater(
        registration.setRegistration(
          action: 'register',
          firebaseIdToken: 'firebase-id-token',
          fcmToken: _token,
        ),
        throwsA(isA<FcmRegistrationConfigurationException>()),
      );
    }
    expect(requests, 0);
    client.close();
  });

  test('rejects short FCM tokens and unknown actions before HTTP', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 200);
    });
    final registration = FcmDeviceRegistration(
      workerBaseUrl: _worker,
      client: client,
      platform: 'android',
    );

    await expectLater(
      registration.setRegistration(
        action: 'register',
        firebaseIdToken: 'firebase-id-token',
        fcmToken: 'too-short',
      ),
      throwsA(isA<FcmRegistrationRequestException>()),
    );
    await expectLater(
      registration.setRegistration(
        action: 'unknown',
        firebaseIdToken: 'firebase-id-token',
        fcmToken: _token,
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(requests, 0);
    client.close();
  });

  test('converts non-success HTTP responses to a registration exception', () async {
    final client = MockClient((_) async => http.Response('{}', 401));
    final registration = FcmDeviceRegistration(
      workerBaseUrl: _worker,
      client: client,
      platform: 'android',
    );

    await expectLater(
      registration.setRegistration(
        action: 'register',
        firebaseIdToken: 'expired-firebase-id-token',
        fcmToken: _token,
      ),
      throwsA(isA<FcmRegistrationRequestException>()),
    );
    client.close();
  });
}
