import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Sara staging Worker. Production has a separate endpoint and must not be
/// substituted here; this test module registers only with staging.
const saraStagingWorkerUrl =
    'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';

abstract interface class FcmDeviceRegistrationClient {
  Future<void> setRegistration({
    required String action,
    required String firebaseIdToken,
    required String fcmToken,
  });
}

/// Sends device registration directly to Sara's authenticated staging Worker.
/// Firebase ID tokens and FCM tokens are sent only over HTTPS and never stored
/// in local preferences or written to logs.
class FcmDeviceRegistration implements FcmDeviceRegistrationClient {
  FcmDeviceRegistration({
    required this.workerBaseUrl,
    http.Client? client,
    String? platform,
  })  : _client = client ?? http.Client(),
        _platform = platform ?? _currentPlatform();

  final String workerBaseUrl;
  final http.Client _client;
  final String _platform;

  static String _currentPlatform() {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'unsupported';
  }

  Uri _endpoint() {
    final rawUrl = workerBaseUrl.trim();
    final uri = Uri.tryParse(rawUrl);
    if (rawUrl.isEmpty ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev' ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FcmRegistrationConfigurationException();
    }
    if (_platform != 'android' && _platform != 'ios') {
      throw const FcmRegistrationConfigurationException();
    }
    return Uri.parse('${rawUrl.replaceFirst(RegExp(r'/+$'), '')}/v1/devices/push');
  }

  @override
  Future<void> setRegistration({
    required String action,
    required String firebaseIdToken,
    required String fcmToken,
  }) async {
    if (action != 'register' && action != 'unregister') {
      throw ArgumentError.value(action, 'action');
    }
    if (firebaseIdToken.isEmpty ||
        fcmToken.length < 100 ||
        fcmToken.length > 4096) {
      throw const FcmRegistrationRequestException();
    }

    final uri = _endpoint();
    final headers = {
      'Authorization': 'Bearer $firebaseIdToken',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    final body = jsonEncode({
      'token': fcmToken,
      if (action == 'register') 'platform': _platform,
    });

    final response = action == 'register'
        ? await _client.post(uri, headers: headers, body: body)
        : await _client.delete(uri, headers: headers, body: jsonEncode({'token': fcmToken}));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const FcmRegistrationRequestException();
    }
  }
}

class FcmRegistrationConfigurationException implements Exception {
  const FcmRegistrationConfigurationException();
}

class FcmRegistrationRequestException implements Exception {
  const FcmRegistrationRequestException();
}
