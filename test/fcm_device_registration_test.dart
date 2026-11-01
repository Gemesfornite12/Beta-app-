import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omnistudio_flutter_prototype/notifications/fcm_device_registration.dart';

void main() {
  test('sends the verified contract with publishable key and Firebase bearer', () async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response('{}', 200);
    });
    final registration = FcmDeviceRegistration(
      projectUrl: 'https://sample.supabase.co/',
      publishableKey: 'publishable-client-key',
      client: client,
      platform: 'android',
    );

    await registration.setRegistration(
      action: 'register',
      firebaseIdToken: 'firebase-id-token',
      fcmToken: 'device-token',
    );

    expect(captured!.url.toString(),
        'https://sample.supabase.co/functions/v1/register-fcm-device');
    expect(captured!.headers['apikey'], 'publishable-client-key');
    expect(captured!.headers['Authorization'], 'Bearer firebase-id-token');
    expect(jsonDecode(captured!.body), {
      'action': 'register',
      'appId': fcmFlutterAppId,
      'platform': 'android',
      'token': 'device-token',
    });
    client.close();
  });

  test('supports unregister with iOS platform', () async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response('{}', 200);
    });
    final registration = FcmDeviceRegistration(
      projectUrl: 'https://sample.supabase.co',
      publishableKey: 'publishable-client-key',
      client: client,
      platform: 'ios',
    );

    await registration.setRegistration(
      action: 'unregister',
      firebaseIdToken: 'firebase-id-token',
      fcmToken: 'device-token',
    );

    expect(jsonDecode(captured!.body)['action'], 'unregister');
    expect(jsonDecode(captured!.body)['platform'], 'ios');
    client.close();
  });

  test('blocks missing configuration and service-role keys before HTTP', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 200);
    });
    final cases = [
      FcmDeviceRegistration(projectUrl: '', publishableKey: 'client', client: client, platform: 'android'),
      FcmDeviceRegistration(projectUrl: 'https://sample.supabase.co', publishableKey: '', client: client, platform: 'android'),
      FcmDeviceRegistration(projectUrl: 'https://sample.supabase.co', publishableKey: 'service_role_secret', client: client, platform: 'android'),
      FcmDeviceRegistration(projectUrl: 'http://sample.supabase.co', publishableKey: 'client', client: client, platform: 'android'),
      FcmDeviceRegistration(projectUrl: 'https://evil.example', publishableKey: 'client', client: client, platform: 'android'),
    ];
    for (final registration in cases) {
      await expectLater(
        registration.setRegistration(
          action: 'register',
          firebaseIdToken: 'firebase-id-token',
          fcmToken: 'device-token',
        ),
        throwsA(isA<FcmRegistrationConfigurationException>()),
      );
    }
    expect(requests, 0);
    client.close();
  });
}
