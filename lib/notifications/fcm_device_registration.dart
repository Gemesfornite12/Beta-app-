import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Client-only configuration. These values are intentionally public/publishable;
/// never put a Supabase service-role key or Firebase service-account key here.
const supabaseProjectUrl = String.fromEnvironment('SUPABASE_PROJECT_URL');
const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const fcmFlutterAppId = 'com.omnistudio.omnistudioFlutterPrototype';

/// Test seam for the already-deployed register-fcm-device Edge Function.
abstract interface class FcmDeviceRegistrationClient {
  Future<void> setRegistration({
    required String action,
    required String firebaseIdToken,
    required String fcmToken,
  });
}

/// Minimal transport for the deployed Edge Function. It does not persist, hash,
/// log, or otherwise retain device/Firebase tokens.
class FcmDeviceRegistration implements FcmDeviceRegistrationClient {
  FcmDeviceRegistration({
    required this.projectUrl,
    required this.publishableKey,
    http.Client? client,
    String? platform,
    String appId = fcmFlutterAppId,
  })  : _client = client ?? http.Client(),
        _platform = platform ?? _currentPlatform(),
        _appId = appId;

  final String projectUrl;
  final String publishableKey;
  final http.Client _client;
  final String _platform;
  final String _appId;

  static String _currentPlatform() {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'unsupported';
  }

  Uri _endpoint() {
    final rawUrl = projectUrl.trim();
    final uri = Uri.tryParse(rawUrl);
    if (rawUrl.isEmpty ||
        uri == null ||
        uri.scheme != 'https' ||
        !uri.host.toLowerCase().endsWith('.supabase.co') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FcmRegistrationConfigurationException();
    }
    if (publishableKey.trim().isEmpty || publishableKey.trim().toLowerCase().contains('service_role')) {
      throw const FcmRegistrationConfigurationException();
    }
    if (_platform != 'android' && _platform != 'ios') {
      throw const FcmRegistrationConfigurationException();
    }
    return Uri.parse('${rawUrl.replaceFirst(RegExp(r'/+$'), '')}/functions/v1/register-fcm-device');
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
    if (firebaseIdToken.isEmpty || fcmToken.isEmpty) {
      throw const FcmRegistrationRequestException();
    }
    final response = await _client.post(
      _endpoint(),
      headers: {
        'apikey': publishableKey.trim(),
        'Authorization': 'Bearer $firebaseIdToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'action': action,
        'appId': _appId,
        'platform': _platform,
        'token': fcmToken,
      }),
    );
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
